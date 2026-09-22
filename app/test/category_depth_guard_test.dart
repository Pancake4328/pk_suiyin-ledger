import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/category_tree_picker_screen.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

/// 二十四期 F2-3：新建子分类深度拦截边界（第 3 级拦截 / 第 2 级放行 /
/// 历史第 4 级仍可显示与编辑删除入口）。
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
  late CategoryNode foodNode;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('depth-user', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;

    // 1 饮食 → 2 奶茶 → 3 蜜雪冰城 → 4 珍珠（历史超限数据）
    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '饮食', type: 'expense');
    final milkTea = await categories.create(
        journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
    final mixue = await categories.create(
        journalId: journalId, parentId: milkTea.id, name: '蜜雪冰城', type: 'expense');
    await categories.create(
        journalId: journalId, parentId: mixue.id, name: '珍珠', type: 'expense');

    foodNode = container
        .read(categoriesControllerProvider)
        .firstWhere((n) => n.category.name == '饮食');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  /// 定位某一行（按标题文字）内的「新建子分类」按钮。
  Finder addButtonOf(String title) => find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(SoftListTile),
        ),
        matching: find.byTooltip('新建子分类'),
      );

  Future<void> pumpManagement(WidgetTester tester) async {
    await tester.pumpWidget(
        wrap(const Scaffold(body: CategoriesManagementScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('分类管理页：第 3 级点「新建子分类」被拦截（提示且不弹创建框）',
      (tester) async {
    await pumpManagement(tester);
    await tester.tap(find.text('饮食（支出）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶茶（支出）'));
    await tester.pumpAndSettle();

    expect(addButtonOf('蜜雪冰城（支出）'), findsOneWidget);
    await tester.tap(addButtonOf('蜜雪冰城（支出）'));
    await tester.pumpAndSettle();

    expect(find.text('最多支持三级分类'), findsOneWidget);
    expect(find.byType(CategoryEditDialog), findsNothing);
  });

  testWidgets('分类管理页：第 2 级点「新建子分类」照常弹创建框', (tester) async {
    await pumpManagement(tester);
    await tester.tap(find.text('饮食（支出）'));
    await tester.pumpAndSettle();

    await tester.tap(addButtonOf('奶茶（支出）'));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryEditDialog), findsOneWidget);
    expect(find.text('最多支持三级分类'), findsNothing);
  });

  testWidgets('分类管理页：历史第 4 级仍可显示，且保留编辑/删除入口', (tester) async {
    await pumpManagement(tester);
    await tester.tap(find.text('饮食（支出）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶茶（支出）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('蜜雪冰城（支出）'));
    await tester.pumpAndSettle();

    expect(find.text('珍珠（支出）'), findsOneWidget);
    expect(find.text('第 4 级'), findsOneWidget);
    // 历史第 4 级不提供「新建子分类」拦截按钮（存在但点击会拦截），
    // 编辑 / 删除入口仍在。
    final pearlRow = find.ancestor(
      of: find.text('珍珠（支出）'),
      matching: find.byType(SoftListTile),
    );
    expect(
      find.descendant(of: pearlRow, matching: find.byTooltip('编辑')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pearlRow, matching: find.byTooltip('删除')),
      findsOneWidget,
    );
  });

  testWidgets('分类选择页：第 3 级「新建分类」被拦截（提示且不弹名称框）',
      (tester) async {
    await tester.pumpWidget(wrap(
      CategoryTreePickerScreen(roots: [foodNode], title: '选择分类'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('饮食').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶茶').first);
    await tester.pumpAndSettle();
    // 蜜雪冰城有子级（历史 4 级），可进入；进入后当前处于第 3 级。
    await tester.tap(find.text('蜜雪冰城').first);
    await tester.pumpAndSettle();

    expect(find.text('珍珠'), findsOneWidget);
    await tester.tap(find.text('新建分类'));
    await tester.pumpAndSettle();

    expect(find.text('最多支持三级分类'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('分类选择页：第 2 级「新建分类」照常弹名称框', (tester) async {
    await tester.pumpWidget(wrap(
      CategoryTreePickerScreen(roots: [foodNode], title: '选择分类'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('饮食').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶茶').first);
    await tester.pumpAndSettle();
    // 当前路径 [饮食, 奶茶]：第 2 级，可在其下新建（第 3 级）。
    await tester.tap(find.text('新建分类'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('新建子分类'), findsOneWidget);
    expect(find.text('最多支持三级分类'), findsNothing);
  });
}
