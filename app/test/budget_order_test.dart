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
import 'package:suiyin_ledger/src/features/budgets/budget_progress_card.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_management_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/reports_screen.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';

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

  group('洞察页预算顺序纯逻辑（二十五期 F3）', () {
    test('有总预算：即使总预算 sort 最大，仍恒第一；分类按 sort 升序', () {
      final ordered = BudgetsController.orderedForDisplay([
        brief(1, sort: 0, name: '分类A'),
        brief(2, sort: 5, name: '分类B'),
        brief(99, sort: 9999, overall: true, name: '账本整体'),
      ]);
      expect(ordered.map((b) => b.categoryName).toList(),
          ['账本整体', '分类A', '分类B']);
      expect(ordered.first.isOverall, isTrue);
    });

    test('无总预算：按 sort 升序，且不含任何整体占位项', () {
      final ordered = BudgetsController.orderedForDisplay([
        brief(1, sort: 3, name: '分类C'),
        brief(2, sort: 1, name: '分类A'),
        brief(3, sort: 2, name: '分类B'),
      ]);
      expect(ordered.map((b) => b.categoryName).toList(), ['分类A', '分类B', '分类C']);
      expect(ordered.any((b) => b.isOverall), isFalse);
      expect(ordered.length, 3, reason: '不插入占位项');
    });

    test('sort 相同时按 id 升序', () {
      final ordered = BudgetsController.orderedForDisplay([
        brief(30, sort: 7, name: 'ID30'),
        brief(10, sort: 7, name: 'ID10'),
        brief(20, sort: 7, name: 'ID20'),
      ]);
      expect(ordered.map((b) => b.id).toList(), [10, 20, 30]);
    });
  });

  group('洞察页/管理页顺序一致（二十五期 F3）', () {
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
      await auth.register('order-user', 'pw123');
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

    testWidgets('洞察页：总预算卡排第一，分类预算按 sort 顺序', (tester) async {
      await register();
      final cA = await category('AAA');
      final cB = await category('BBB');
      final bA = await budgetFor(cA);
      final bB = await budgetFor(cB);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      // 分类顺序设为 BBB、AAA（与管理页拖拽一致）。
      await budgets.reorder([bB, bA]);
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final overallY = tester.getTopLeft(find.text('账本整体预算（月）')).dy;
      final bY = tester.getTopLeft(find.text('BBB预算（月）')).dy;
      final aY = tester.getTopLeft(find.text('AAA预算（月）')).dy;
      expect(overallY, lessThan(bY), reason: '总预算固定第一');
      expect(bY, lessThan(aY), reason: '分类预算按 sort 升序');
    });

    testWidgets('管理页与洞察页顺序一致：均为 总预算 → BBB → AAA', (tester) async {
      await register();
      final cA = await category('AAA');
      final cB = await category('BBB');
      final bA = await budgetFor(cA);
      final bB = await budgetFor(cB);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.reorder([bB, bA]);
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BudgetsManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final overallY = tester.getTopLeft(find.text('账本整体')).dy;
      final bY = tester.getTopLeft(find.text('BBB')).dy;
      final aY = tester.getTopLeft(find.text('AAA')).dy;
      expect(overallY, lessThan(bY));
      expect(bY, lessThan(aY));
    });

    testWidgets('洞察页预算区为一张大卡片：子卡与「预算设置」都在其内', (tester) async {
      await register();
      final cA = await category('AAA');
      final cB = await category('BBB');
      await budgetFor(cA);
      await budgetFor(cB);
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 设置入口仅一个，且归属标题为「预算」的大卡片。
      expect(find.text('预算设置'), findsOneWidget);
      final bigCard = find.ancestor(
        of: find.text('预算设置'),
        matching: find.byType(SectionCard),
      );
      expect(bigCard, findsOneWidget);
      expect(
        find.descendant(of: bigCard, matching: find.byType(BudgetCard)),
        findsNWidgets(2),
        reason: '预算子卡应包在大卡片内',
      );
    });

    testWidgets('无预算：仍是一张大卡片并含「预算设置」入口', (tester) async {
      await register();

      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('预算设置'), findsOneWidget);
      final bigCard = find.ancestor(
        of: find.text('预算设置'),
        matching: find.byType(SectionCard),
      );
      expect(
        find.descendant(
          of: bigCard,
          matching: find.textContaining('暂无预算'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('预算子卡间距收紧（相邻子卡垂直间隙 ≤ 10）', (tester) async {
      await register();
      final cA = await category('AAA');
      final cB = await category('BBB');
      await budgetFor(cA);
      await budgetFor(cB);
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final cards = find.byType(BudgetCard);
      expect(cards, findsNWidgets(2));
      final gap = tester.getRect(cards.at(1)).top -
          tester.getRect(cards.at(0)).bottom;
      expect(gap, lessThanOrEqualTo(10), reason: '子卡间距应明显收紧（实际 $gap）');
    });
  });
}
