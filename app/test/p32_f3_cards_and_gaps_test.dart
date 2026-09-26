import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/backup_page.dart';
import 'package:suiyin_ledger/src/features/tags/tags_management_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

import 'support/render_helper.dart';

/// 三十二期 F3 渲染核验输出目录（不用 /tmp）。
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

/// 三十二期 F3：卡片化补齐（备份与恢复）＋「新建」卡间距＋全站同类排查。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  group('p32-F3 全站同类排查（源码锁）', () {
    test('备份与恢复页已卡片化：用 SoftGroupCard/SoftListTile，无平铺 SwitchListTile/ListTile',
        () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/backup_page.dart',
      ).readAsStringSync();
      expect(src.contains('SoftGroupCard('), isTrue, reason: '应使用分组圆角卡片');
      expect(src.contains('SoftListTile('), isTrue, reason: '行应使用统一列表行');
      // 不再有平铺行（SwitchListTile / 裸 ListTile）。
      expect(RegExp(r'\bSwitchListTile\(').hasMatch(src), isFalse);
      expect(RegExp(r'(?<![A-Za-z])ListTile\(').hasMatch(src), isFalse);
    });

    test('「新建」卡片不再显式清零边距（标签/分类管理）', () {
      const files = [
        'lib/src/features/tags/tags_management_screen.dart',
        'lib/src/features/categories/categories_management_screen.dart',
      ];
      for (final rel in files) {
        final src = File('${appRoot()}/$rel').readAsStringSync();
        expect(src.contains('margin: EdgeInsets.zero'), isFalse,
            reason: '$rel 的「新建」卡应使用默认卡片间标准间距，而非紧贴');
        expect(src.contains('SoftGroupCard('), isTrue);
      }
    });

    test('排查清单：这些页面本就有卡片承载（无平铺列表待补）', () {
      // 逐项固化「已卡片化」页面，避免回退为平铺。
      const carded = {
        'lib/src/features/budgets/budgets_management_screen.dart': [
          'SectionCard('
        ],
        'lib/src/features/categories/categories_management_screen.dart': [
          'SoftGroupCard('
        ],
        'lib/src/features/tags/tags_management_screen.dart': [
          'SoftGroupCard('
        ],
        'lib/src/features/accounts/accounts_management_screen.dart': [
          'SoftGroupCard('
        ],
        'lib/src/features/settings/icon_management_screen.dart': [
          'SoftGroupCard('
        ],
        'lib/src/features/settings/settings_screen.dart': [
          'SoftGroupCard('
        ],
        'lib/src/features/settings/about_screen.dart': ['SectionCard('],
        'lib/src/features/settings/version_info_screen.dart': ['SectionCard('],
        'lib/src/features/settings/recurrence_management_screen.dart': [
          'SectionCard('
        ],
        // 三十二期 F4：资产页改为「每账户一张独立卡片」（AccountCardRow + 圆角卡），
        // 不再是 SoftGroupCard 分组容器。
        'lib/src/features/accounts/assets_screen.dart': [
          'AccountCardRow(',
          'AppTokens.radiusCard',
        ],
        'lib/src/features/transactions/search_screen.dart': ['SoftGroupCard('],
      };
      for (final entry in carded.entries) {
        final src = File('${appRoot()}/${entry.key}').readAsStringSync();
        for (final token in entry.value) {
          expect(src.contains(token), isTrue,
              reason: '${entry.key} 应继续以 $token 承载（卡片风格）');
        }
      }
    });
  });

  group('p32-F3 备份与恢复页：卡片化后行为不退化', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('分组卡片承载 + 自动备份开关可切换', (tester) async {
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(Colors.teal),
            home: const BackupPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 卡片化：两个分组卡片（自动备份 / 恢复）。
      expect(find.byType(SoftGroupCard), findsNWidgets(2));
      expect(find.byType(SoftListTile), findsNWidgets(5));
      expect(find.text('立即备份一次'), findsOneWidget);
      expect(find.text('导出备份文件'), findsOneWidget);
      expect(find.text('打开备份文件夹'), findsOneWidget);
      expect(find.text('从备份文件恢复'), findsOneWidget);

      // 开关行为不变：初始关闭 → 点击开启。
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });
  });

  // 逐页出图：备份与恢复（卡片化）+ 分类/标签管理（新建卡间距）。
  group('p32-F3 渲染核验 PNG（中文可读）', () {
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
          .register('p32-f3r', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      final journalId = journals.currentJournalId!;
      final categories = container.read(categoriesControllerProvider.notifier);
      await categories.create(
        journalId: journalId,
        name: '餐饮',
        type: 'expense',
        icon: 'material:restaurant',
      );
      await categories.create(
        journalId: journalId,
        name: '交通',
        type: 'expense',
        icon: 'material:directions_bus',
      );
      final tags = container.read(tagsControllerProvider.notifier);
      await tags.create('生活', color: '#C0654F');
      await tags.create('工作', color: '#5B7FC7');
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<File> render(
      WidgetTester tester,
      Widget page,
      String name, {
      bool wrapScaffold = false,
    }) =>
        renderToPng(
          tester,
          UncontrolledProviderScope(
            container: container,
            child: Theme(
              data: _cjkTheme(AppTheme.light(Colors.teal)),
              child: wrapScaffold ? Scaffold(body: SafeArea(child: page)) : page,
            ),
          ),
          '$_outDir/$name',
          size: const Size(420, 640),
        );

    testWidgets('备份与恢复（分组卡片）', (tester) async {
      final file =
          await render(tester, const BackupPage(), 'p32_f3_backup.png');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('分类管理（新建卡与内容卡不相贴）', (tester) async {
      final file = await render(
        tester,
        const CategoriesManagementScreen(),
        'p32_f3_categories.png',
        wrapScaffold: true,
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('标签管理（新建卡与内容卡不相贴）', (tester) async {
      final file = await render(
        tester,
        const TagsManagementScreen(),
        'p32_f3_tags.png',
        wrapScaffold: true,
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
