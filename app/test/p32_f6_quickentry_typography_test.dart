import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_editor.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/amount_text.dart';

import 'support/render_helper.dart';

/// 三十二期 F6 渲染核验输出目录（不用 /tmp）。
const String _outDir = '/home/pancake/p32_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  group('p32-F6 记一笔页字体体系（源码锁）', () {
    const rel = 'lib/src/features/transactions/quick_entry_screen.dart';

    test('字号一律走 AppTokens，无写死数值', () {
      final src = File('${appRoot()}/$rel').readAsStringSync();
      final literals = RegExp(r'fontSize:\s*[0-9]').allMatches(src).toList();
      expect(
        literals,
        isEmpty,
        reason: '存在写死的 fontSize（应改用 AppTokens.font*）：'
            '${literals.map((m) => m.group(0)).toList()}',
      );
      expect(src.contains('fontSize: AppTokens.'), isTrue, reason: '应使用字号令牌');
    });

    test('颜色一律走令牌（无裸 Colors.grey / 未分层灰色）', () {
      final src = File('${appRoot()}/$rel').readAsStringSync();
      expect(src.contains('Colors.grey'), isFalse,
          reason: '次要说明应统一用 AppTokens.textTertiary');
    });
  });

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p32-f6', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    final journalId = journals.currentJournalId!;
    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
    await container.read(categoriesControllerProvider.notifier).create(
          journalId: journalId,
          name: '餐饮',
          type: 'expense',
          icon: 'material:restaurant',
        );
    await container.read(tagsControllerProvider.notifier).create(
          '生活',
          color: '#C0654F',
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          // initialType: 'adjust' → 直达「填写信息」表单步。
          home: const QuickEntryScreen(initialType: 'adjust'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 收集页面内所有显式字号（AmountText 的金额 hero 属刻意放大，排除）。
  List<double> pageFontSizes(WidgetTester tester) {
    final sizes = <double>[];
    for (final e in find.byType(Text).evaluate()) {
      if (find
          .ancestor(of: find.byWidget(e.widget), matching: find.byType(AmountText))
          .evaluate()
          .isNotEmpty) {
        continue;
      }
      final w = e.widget as Text;
      final size = w.style?.fontSize;
      if (size != null) sizes.add(size);
    }
    return sizes;
  }

  group('p32-F6 记一笔页字号/颜色层级', () {
    testWidgets('标题最大；内容值 14.5、次要说明 12 各归其层且同层同色', (tester) async {
      await pumpForm(tester);

      // 标题层：步骤标题 = titleMedium(16)。
      final title = tester.widget<Text>(find.text('填写信息'));
      expect(title.style?.fontSize, 16, reason: '步骤标题为页面内最大常规文本');

      // 内容值层：类型横幅 = fontTileTitle(14.5)。
      final banner = tester.widget<Text>(find.textContaining('调账 · '));
      expect(banner.style?.fontSize, AppTokens.fontTileTitle);
      expect(banner.style!.fontSize!, lessThan(title.style!.fontSize!),
          reason: '内容不得大于标题');

      // 日期值 = fontTileTitle(14.5) + 主文本色。
      final dateText = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final date = tester.widget<Text>(find.text(dateText));
      expect(date.style?.fontSize, AppTokens.fontTileTitle);
      expect(date.style?.color, AppTokens.textPrimary);

      // 次要说明层：'标签（可多选）' = fontTileSubtitle(12) + textTertiary。
      final tagsLabel = tester.widget<Text>(find.text('标签（可多选）'));
      expect(tagsLabel.style?.fontSize, AppTokens.fontTileSubtitle);
      expect(tagsLabel.style?.color, AppTokens.textTertiary);

      // 页面内所有显式常规字号均 ≤ 标题 16（无内容大于标题）。
      final sizes = pageFontSizes(tester);
      expect(sizes, isNotEmpty);
      expect(sizes.every((s) => s <= 16), isTrue,
          reason: '存在大于标题(16)的常规文本字号：$sizes');
    });

    testWidgets('打开「设为周期记账」后仍无内容大于标题', (tester) async {
      await pumpForm(tester);
      expect(find.byType(RecurrenceEditorForm), findsNothing);

      await tester.tap(find.text('设为周期记账'));
      await tester.pumpAndSettle();
      expect(find.byType(RecurrenceEditorForm), findsOneWidget);

      final sizes = pageFontSizes(tester);
      expect(sizes.every((s) => s <= 16), isTrue,
          reason: '打开态存在大于标题(16)的常规文本字号：$sizes');
    });
  });

  group('p32-F6 渲染核验 PNG（中文可读）', () {
    Future<File> render(WidgetTester tester, String name,
        {bool openRecurrence = false}) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const QuickEntryScreen(initialType: 'adjust'),
          ),
        ),
        '$_outDir/$name',
        size: const Size(420, 900),
        afterPump: () async {
          if (openRecurrence) {
            await tester.tap(find.text('设为周期记账'));
            await tester.pumpAndSettle();
          }
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
      return file;
    }

    testWidgets('关闭态（填写信息）', (tester) async {
      await render(tester, 'p32_f6_quickentry_closed.png');
    });

    testWidgets('打开态（设为周期记账）', (tester) async {
      await render(tester, 'p32_f6_quickentry_open.png', openRecurrence: true);
    });
  });
}
