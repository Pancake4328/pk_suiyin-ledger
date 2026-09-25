import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_editor.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';

import 'support/render_helper.dart';

/// 三十期 F7 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p30_render';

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

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p30-f7', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journals.currentJournalId!,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: child,
        ),
      );

  Future<void> pumpEntry(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // adjust 直达表单步，直接核验账户行与周期区块。
    await tester.pumpWidget(wrap(const QuickEntryScreen(initialType: 'adjust')));
    await tester.pumpAndSettle();
  }

  testWidgets('F7：账户行在「设为周期记账」之前', (tester) async {
    await pumpEntry(tester);

    final accountDy = tester.getTopLeft(find.text('账户')).dy;
    final recurDy = tester.getTopLeft(find.text('设为周期记账')).dy;
    expect(accountDy, lessThan(recurDy),
        reason: '账户行必须排在「设为周期记账」之前（F7 / I6）');
  });

  testWidgets('F7：周期区块与账户行同款（无白卡 SectionCard、boxed 容器）',
      (tester) async {
    await pumpEntry(tester);

    // 不再使用突兀的白卡。
    expect(find.byType(SectionCard), findsNothing);

    // 周期区块与账户行同款：surfaceSunk + radiusControl 的 Material。
    Material boxOf(String label) => tester.widget<Material>(find
        .ancestor(of: find.text(label), matching: find.byType(Material))
        .first);

    for (final label in ['账户', '设为周期记账']) {
      final mat = boxOf(label);
      expect(mat.color, AppTokens.surfaceSunk, reason: '「$label」应为 boxed 容器');
      final radius = mat.borderRadius as BorderRadius?;
      expect(radius?.topLeft.x, AppTokens.radiusControl);
    }
  });

  testWidgets('F7：关闭态卡片内无多余内容（不渲染周期编辑器）', (tester) async {
    await pumpEntry(tester);
    expect(find.byType(RecurrenceEditorForm), findsNothing);
    expect(find.text('自动生成'), findsNothing);
  });

  testWidgets('F7：打开态内嵌共享周期编辑器', (tester) async {
    await pumpEntry(tester);
    await tester.ensureVisible(find.text('设为周期记账'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设为周期记账'));
    await tester.pumpAndSettle();
    expect(find.byType(RecurrenceEditorForm), findsOneWidget);
  });

  group('F7 渲染核验 PNG（中文可读）', () {
    Future<void> render(
      WidgetTester tester,
      String name, {
      required bool enabled,
    }) async {
      final file = await renderToPng(
        tester,
        wrap(const QuickEntryScreen(initialType: 'adjust')),
        '$_outDir/$name',
        size: const Size(400, 780),
        afterPump: () async {
          await tester.ensureVisible(find.text('设为周期记账'));
          await tester.pumpAndSettle();
          if (enabled) {
            await tester.tap(find.text('设为周期记账'));
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.text('设为周期记账'));
            await tester.pumpAndSettle();
          }
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(tester.takeException(), isNull);
    }

    testWidgets('关闭态出图', (tester) async {
      await render(tester, 'p30_f7_quickentry_off.png', enabled: false);
    });

    testWidgets('打开态出图', (tester) async {
      await render(tester, 'p30_f7_quickentry_on.png', enabled: true);
    });
  });
}
