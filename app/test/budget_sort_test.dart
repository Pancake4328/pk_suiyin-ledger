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
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_management_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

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

  BudgetBrief brief(
    int id, {
    int sort = 0,
    bool overall = false,
    String name = 'x',
  }) =>
      BudgetBrief(
        id: id,
        journalId: 1,
        categoryIds: overall ? const [] : [id],
        categoryName: name,
        period: BudgetPeriod.month,
        amount: 100,
        periodStart: DateTime(2026, 1, 1),
        recurring: true,
        sort: sort,
      );

  group('预算排序纯逻辑（二十五期 F2）', () {
    test('orderedForDisplay：整体预算恒第一，分类预算按 sort、同值按 id', () {
      final list = [
        brief(30, sort: 2, name: 'c30'),
        brief(9, overall: true, name: '总额'),
        brief(20, sort: 1, name: 'c20'),
        brief(10, sort: 1, name: 'c10'),
      ];
      final ordered = BudgetsController.orderedForDisplay(list);
      expect(ordered.first.isOverall, isTrue);
      // 分类：sort 1 的 10/20（id 升序），再 sort 2 的 30。
      expect(ordered.map((b) => b.id).toList(), [9, 10, 20, 30]);
    });

    test('moveCategoryOrder：正常移动 / oldIndex 越界拒绝 / newIndex 夹取 / 空', () {
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], 0, 2), [2, 3, 1]);
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], 2, 0), [3, 1, 2]);
      // oldIndex 越界 → 原顺序（移动被拒，不产生错误数据）
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], 5, 0), [1, 2, 3]);
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], -1, 0), [1, 2, 3]);
      // newIndex 越界 → 夹取到合法区间
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], 0, 99), [2, 3, 1]);
      expect(BudgetsController.moveCategoryOrder([1, 2, 3], 2, -5), [3, 1, 2]);
      expect(BudgetsController.moveCategoryOrder([], 0, 0), isEmpty);
    });
  });

  group('预算排序持久化（二十五期 F2）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late AuthController auth;
    late JournalsController journals;
    late CategoriesController categories;
    late BudgetsController budgets;
    late int journalId;

    ProviderContainer makeContainer() => ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      await db.delete(db.budgets).go();
      await db.delete(db.budgetCategories).go();
      await db.delete(db.transactions).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
      container = makeContainer();
      auth = container.read(authControllerProvider.notifier);
      journals = container.read(journalsControllerProvider.notifier);
      categories = container.read(categoriesControllerProvider.notifier);
      budgets = container.read(budgetsControllerProvider.notifier);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> register() async {
      await auth.register('sort-budget-user', 'pw123');
      await journals.load();
      journalId = journals.currentJournalId!;
    }

    Future<int> category(String name) async {
      final c = await categories.create(
        journalId: journalId,
        name: name,
        type: 'expense',
      );
      return c.id;
    }

    Future<int> budgetFor(int categoryId) async {
      await budgets.create(
        journalId: journalId,
        categoryIds: [categoryId],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();
      return budgets.state
          .firstWhere((b) => b.categoryIds.contains(categoryId))
          .id;
    }

    List<int> displayCategoryIds() => BudgetsController.orderedForDisplay(
          budgets.state,
        ).where((b) => !b.isOverall).map((b) => b.id).toList();

    List<String> displayCategoryNames() => BudgetsController.orderedForDisplay(
          budgets.state,
        ).where((b) => !b.isOverall).map((b) => b.categoryName).toList();

    test('reorder 后重新 load（等价重启）顺序保持', () async {
      await register();
      final c1 = await category('AAA');
      final c2 = await category('BBB');
      final c3 = await category('CCC');
      final b1 = await budgetFor(c1);
      final b2 = await budgetFor(c2);
      final b3 = await budgetFor(c3);
      expect(displayCategoryNames(), ['AAA', 'BBB', 'CCC']);

      await budgets.reorder([b3, b1, b2]);
      await budgets.load();

      expect(displayCategoryNames(), ['CCC', 'AAA', 'BBB']);
    });

    test('reorder 后新建预算追加在末尾', () async {
      await register();
      final c1 = await category('AAA');
      final c2 = await category('BBB');
      final b1 = await budgetFor(c1);
      final b2 = await budgetFor(c2);
      await budgets.reorder([b2, b1]);

      final c3 = await category('CCC');
      await budgetFor(c3);
      await budgets.load();

      expect(displayCategoryNames(), ['BBB', 'AAA', 'CCC']);
    });

    test('整体预算恒第一，即使其 sort 值排在分类之后', () async {
      await register();
      final c1 = await category('AAA');
      final overallId = await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgetFor(c1);
      await budgets.load();

      // 人为把整体预算 sort 设为很大，验证展示时仍固定第一。
      await db.customStatement('UPDATE budgets SET sort = 9999 WHERE id = $overallId');
      await budgets.load();

      final ordered = BudgetsController.orderedForDisplay(budgets.state);
      expect(ordered.first.isOverall, isTrue);
      expect(ordered.first.id, overallId);
    });

    test('sort 相同时按 id 升序兜底', () async {      await register();
      final c1 = await category('AAA');
      final c2 = await category('BBB');
      final b1 = await budgetFor(c1);
      final b2 = await budgetFor(c2);
      // 人为制造 sort 相同。
      await db.customStatement('UPDATE budgets SET sort = 5');
      await budgets.load();

      final ids = displayCategoryIds();
      expect(ids, [b1, b2], reason: 'id $b1 < $b2，同 sort 按 id 升序');
    });

    test('reorder 不改 budgets.state 的 id 顺序（洞察页顺序暂不变）', () async {
      await register();
      final c1 = await category('AAA');
      final c2 = await category('BBB');
      final b1 = await budgetFor(c1);
      final b2 = await budgetFor(c2);

      await budgets.reorder([b2, b1]);
      await budgets.load();

      // 洞察页/主页等消费的原始 state 仍按 id 升序（F3 才切换顺序）。
      expect(budgets.state.map((b) => b.id).toList(), [b1, b2]);
      // 管理页展示顺序按 sort。
      expect(displayCategoryIds(), [b2, b1]);
    });

    testWidgets('管理页：整体预算在前且无拖拽手柄，分类预算有手柄', (tester) async {
      await register();
      final c1 = await category('AAA');
      final c2 = await category('BBB');
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgetFor(c1);
      await budgetFor(c2);
      await budgets.load();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BudgetsManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('整体预算'), findsOneWidget);
      expect(find.text('分类预算 · 月'), findsOneWidget);
      // 只有分类预算有拖拽手柄。
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
      // 「账本整体」行在分类行之上。
      final overallY = tester.getTopLeft(find.text('账本整体')).dy;
      final catY = tester.getTopLeft(find.text('AAA')).dy;
      expect(overallY, lessThan(catY));
    });
  });
}
