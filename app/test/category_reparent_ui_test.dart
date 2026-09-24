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
import 'package:suiyin_ledger/src/features/categories/category_parent_picker_screen.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

/// 二十八期 F1：父级选择页（平铺 / 只列同类型 / 无（顶级））与
/// 编辑/新建弹窗「父级分类」项回归。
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
  late int milkTeaId;
  late int trafficId;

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
    await auth.register('reparent-ui', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;
    categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '饮食', type: 'expense');
    final milkTea = await categories.create(
        journalId: journalId,
        parentId: food.id,
        name: '奶茶',
        type: 'expense');
    await categories.create(
        journalId: journalId,
        parentId: milkTea.id,
        name: '蜜雪冰城',
        type: 'expense');
    final traffic = await categories.create(
        journalId: journalId, name: '交通', type: 'expense');
    await categories.create(
        journalId: journalId, name: '工资', type: 'income');
    milkTeaId = milkTea.id;
    trafficId = traffic.id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  group('父级选择页', () {
    testWidgets('只列同类型分类，且首格为「无（顶级分类）」', (tester) async {
      await tester.pumpWidget(
          wrap(const CategoryParentPickerScreen(type: 'expense')));
      await tester.pumpAndSettle();

      expect(find.text('无（顶级分类）'), findsOneWidget);
      expect(find.text('饮食'), findsOneWidget);
      expect(find.text('饮食-奶茶'), findsOneWidget);
      expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);
      expect(find.text('交通'), findsOneWidget);
      expect(find.text('工资'), findsNothing, reason: '收入分类不该出现在支出父级选择里');
    });

    testWidgets('选中分类 → 返回其 id', (tester) async {
      ParentSelection? result;
      await tester.pumpWidget(wrap(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            Navigator.of(context).push<ParentSelection>(
              MaterialPageRoute(
                builder: (_) =>
                    const CategoryParentPickerScreen(type: 'expense'),
              ),
            ).then((v) => result = v);
          },
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('交通'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.parentId, trafficId);
    });

    testWidgets('选中「无（顶级分类）」→ 返回 parentId=null 的结果', (tester) async {
      ParentSelection? result;
      await tester.pumpWidget(wrap(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            Navigator.of(context).push<ParentSelection>(
              MaterialPageRoute(
                builder: (_) => const CategoryParentPickerScreen(
                    type: 'expense', selectedId: 1),
              ),
            ).then((v) => result = v);
          },
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('无（顶级分类）'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.parentId, isNull);
    });
  });

  group('编辑弹窗', () {
    testWidgets('显示当前父级完整路径，点开选择页改选后标签更新', (tester) async {
      final milkTea = await (db.select(db.categories)
            ..where((t) => t.id.equals(milkTeaId)))
          .getSingle();
      await tester.pumpWidget(wrap(Scaffold(
        body: CategoryEditDialog(controller: categories, category: milkTea),
      )));
      await tester.pumpAndSettle();

      expect(find.text('饮食'), findsOneWidget, reason: '当前父级路径');

      await tester.tap(find.text('饮食'));
      await tester.pumpAndSettle();
      expect(find.text('选择父级分类'), findsOneWidget);

      await tester.tap(find.text('交通'));
      await tester.pumpAndSettle();
      expect(find.byType(CategoryParentPickerScreen), findsNothing);
      expect(find.text('交通'), findsOneWidget, reason: '改选后标签更新为新父级');
    });
  });

  group('新建弹窗', () {
    testWidgets('选择父级后保存，落库 parentId 正确', (tester) async {
      await tester.pumpWidget(wrap(Scaffold(
        body: CategoryEditDialog(controller: categories, initialType: 'expense'),
      )));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '打车');
      await tester.tap(find.text('无（顶级分类）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('交通'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final created = await (db.select(db.categories)
            ..where((t) => t.name.equals('打车')))
          .getSingle();
      expect(created.parentId, trafficId);
      expect(find.byType(CategoryEditDialog), findsNothing);
    });

    testWidgets('选到三级父级保存 → 提示最多三级且不创建', (tester) async {
      await tester.pumpWidget(wrap(Scaffold(
        body: CategoryEditDialog(controller: categories, initialType: 'expense'),
      )));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '珍珠');
      await tester.tap(find.text('无（顶级分类）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('饮食-奶茶-蜜雪冰城'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('最多支持三级分类'), findsOneWidget);
      final found = await (db.select(db.categories)
            ..where((t) => t.name.equals('珍珠')))
          .get();
      expect(found, isEmpty, reason: '超深拒绝，不应落库');
      // 编辑框未关闭，可继续修改。
      expect(find.byType(CategoryEditDialog), findsOneWidget);
    });
  });
}
