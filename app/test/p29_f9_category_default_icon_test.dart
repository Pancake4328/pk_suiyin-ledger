import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';

import 'support/render_helper.dart';

/// 二十九期 F9 渲染核验输出（刻意不用 /tmp）。
const String _png = '/home/pancake/p29_render/p29_f9_category_top.png';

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
  late CategoriesController categories;
  late Category food;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final AuthController auth = container.read(authControllerProvider.notifier);
    final JournalsController journals =
        container.read(journalsControllerProvider.notifier);
    await auth.register('p29-f9', 'pw123');
    await journals.load();
    categories = container.read(categoriesControllerProvider.notifier);
    food = await categories.create(
      journalId: journals.currentJournalId!,
      name: '饮食',
      type: 'expense',
      icon: 'material:restaurant',
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: child)),
      );

  Future<Category> rowByName(String name) =>
      (db.select(db.categories)..where((t) => t.name.equals(name))).getSingle();

  testWidgets('新建子分类：图标默认跟随父分类', (tester) async {
    await tester.pumpWidget(
        wrap(CategoryEditDialog(controller: categories, parent: food)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '奶茶');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final created = await rowByName('奶茶');
    expect(created.parentId, food.id);
    expect(created.icon, 'material:restaurant', reason: '默认跟随父分类图标');
  });

  testWidgets('新建子分类：手动改图标后以手动为准', (tester) async {
    await tester.pumpWidget(
        wrap(CategoryEditDialog(controller: categories, parent: food)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '咖啡店');
    // 打开图标选择器，选「咖啡」。
    await tester.tap(find.text('图标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('咖啡'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final created = await rowByName('咖啡店');
    expect(created.icon, 'material:local_cafe', reason: '手动选择优先于父图标');
  });

  testWidgets('新建顶级分类：使用默认分类图标', (tester) async {
    await tester.pumpWidget(wrap(
        CategoryEditDialog(controller: categories, initialType: 'expense')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '交通');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final created = await rowByName('交通');
    expect(created.parentId, isNull);
    expect(created.icon, AppIcons.fallbackCategory.key);
  });

  testWidgets('编辑已有分类：不自动改图标', (tester) async {
    await tester.pumpWidget(
        wrap(CategoryEditDialog(controller: categories, category: food)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '饮食改名');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final updated = await rowByName('饮食改名');
    expect(updated.icon, 'material:restaurant', reason: '编辑不自动改图标');
  });

  testWidgets('分类管理页：新建入口在顶部操作区（渲染核验出图）', (tester) async {
    final file = await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: const Scaffold(
            body: SafeArea(child: CategoriesManagementScreen()),
          ),
        ),
      ),
      _png,
      size: const Size(420, 720),
    );

    expect(file.path, _png);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
  });
}
