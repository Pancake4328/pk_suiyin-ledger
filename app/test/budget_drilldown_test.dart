import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_progress_card.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/reports_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/day_group_header.dart';
import 'package:suiyin_ledger/src/shared/ui/tx_list_tile.dart';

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
  late AuthController auth;
  late JournalsController journals;
  late CategoriesController categories;
  late TransactionsController transactions;
  late BudgetsController budgets;
  late int journalId;
  late int accountId;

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
    transactions = container.read(transactionsControllerProvider.notifier);
    budgets = container.read(budgetsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('budget-drill-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );
    accountId = account.id;
  }

  Future<int> createCategory(String name, {int? parentId}) async {
    final c = await categories.create(
      journalId: journalId,
      name: name,
      type: 'expense',
      parentId: parentId,
    );
    return c.id;
  }

  Future<void> addExpense(
    int amount, {
    int? categoryId,
    required DateTime datetime,
  }) async {
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: amount,
      categoryId: categoryId,
      datetime: datetime,
    );
  }

  Future<List<Transaction>> rowsOn(BudgetBrief b) =>
      BudgetsController.transactionsThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: b.periodStart,
      );

  Future<int> spentOn(BudgetBrief b) => BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: b.periodStart,
      );

  Future<int> sumOf(BudgetBrief b) async =>
      (await rowsOn(b)).fold<int>(0, (s, t) => s + t.amount);

  group('预算流水口径自洽（二十六期 F3）', () {
    test('父子分类：列表金额合计 == 卡片消耗，含后代、排除无关分类、时间倒序', () async {
      await register();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);
      final mixueId = await createCategory('蜜雪冰城', parentId: milkTeaId);
      final trafficId = await createCategory('交通');

      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 200000,
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [milkTeaId],
        period: BudgetPeriod.month,
        amount: 50000,
      );
      await budgets.load();

      final now = DateTime.now();
      await addExpense(100, categoryId: mixueId, datetime: DateTime(now.year, now.month, 5, 12));
      await addExpense(50, categoryId: milkTeaId, datetime: DateTime(now.year, now.month, 4, 12));
      await addExpense(30, categoryId: foodId, datetime: DateTime(now.year, now.month, 3, 12));
      await addExpense(999, categoryId: trafficId, datetime: DateTime(now.year, now.month, 2, 12));

      final food = budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));
      final milk = budgets.state.firstWhere((b) => b.categoryIds.contains(milkTeaId));
      final overall = budgets.state.firstWhere((b) => b.isOverall);

      // 口径自洽：列表金额合计 == 卡片消耗。
      expect(await sumOf(food), await spentOn(food));
      expect(await sumOf(milk), await spentOn(milk));
      expect(await sumOf(overall), await spentOn(overall));
      expect(await spentOn(food), 180);
      expect(await spentOn(milk), 150);

      final foodRows = await rowsOn(food);
      expect(foodRows.map((t) => t.amount).toList(), [100, 50, 30]);
      // 无关分类（交通）不进入饮食预算。
      expect(foodRows.any((t) => t.categoryId == trafficId), isFalse);
      // 时间倒序。
      for (var i = 0; i + 1 < foodRows.length; i++) {
        expect(
          foodRows[i].datetime.isAfter(foodRows[i + 1].datetime) ||
              foodRows[i].datetime.isAtSameMomentAs(foodRows[i + 1].datetime),
          isTrue,
          reason: '应时间倒序',
        );
      }
    });

    test('整体预算：列出周期内全部支出（含无分类归属）', () async {
      await register();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.load();
      final overall = budgets.state.single;

      final now = DateTime.now();
      await addExpense(70, datetime: DateTime(now.year, now.month, 2, 12)); // 无分类
      await addExpense(30, categoryId: milkTeaId, datetime: DateTime(now.year, now.month, 3, 12));

      final rows = await rowsOn(overall);
      expect(rows.length, 2);
      expect(rows.fold<int>(0, (s, t) => s + t.amount), 100);
      expect(await sumOf(overall), await spentOn(overall));
    });

    test('空周期：列表为空、消耗为 0', () async {
      await register();
      final foodId = await createCategory('饮食');
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();
      final food = budgets.state.single;

      final now = DateTime.now();
      // 落在周期之外。
      await addExpense(500, categoryId: foodId, datetime: DateTime(now.year, now.month - 2, 15, 12));

      expect(await rowsOn(food), isEmpty);
      expect(await spentOn(food), 0);
    });

    test('删除分类的预算：历史流水仍按已删分类 id 归集，名称回退「已删分类」', () async {
      await register();
      final tempId = await createCategory('临时');
      await budgets.create(
        journalId: journalId,
        categoryIds: [tempId],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();
      final now = DateTime.now();
      await addExpense(500, categoryId: tempId, datetime: DateTime(now.year, now.month, 5, 12));

      await categories.delete(tempId);
      await budgets.load();
      final brief = budgets.state.single;
      expect(brief.categoryName, '已删分类');

      final rows = await rowsOn(brief);
      expect(rows.length, 1);
      expect(rows.single.amount, 500);
      expect(await sumOf(brief), await spentOn(brief));
      expect(await spentOn(brief), 500);
    });
  });

  group('预算流水页（二十六期 F3）', () {
    testWidgets('页头展示额度/已用/剩余，列表复用 TxListTile 且行数正确', (tester) async {
      await register();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.load();
      final brief = budgets.state.single;
      final now = DateTime.now();
      await addExpense(100, categoryId: milkTeaId, datetime: DateTime(now.year, now.month, 3, 12));
      await addExpense(30, categoryId: foodId, datetime: DateTime(now.year, now.month, 2, 12));
      final spent = await spentOn(brief);

      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BudgetTransactionsScreen(budget: brief, spent: spent),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('预算流水'), findsOneWidget);
      expect(find.text('额度'), findsOneWidget);
      expect(find.text('已用'), findsOneWidget);
      expect(find.text('剩余'), findsOneWidget);
      expect(find.byType(TxListTile), findsNWidgets(2));
      // 二十九期 F2：按天分组，日头复用共享 DayGroupHeader（两笔各占一天）。
      expect(find.byType(DayGroupHeader), findsNWidgets(2));
      // 日头「当日合计」与该笔流水金额同文案，故各出现两次。
      expect(find.text('-¥1.00'), findsNWidgets(2));
      expect(find.text('-¥0.30'), findsNWidgets(2));
    });

    testWidgets('空周期：显示空态', (tester) async {
      await register();
      final foodId = await createCategory('饮食');
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();
      final brief = budgets.state.single;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BudgetTransactionsScreen(budget: brief, spent: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('本期暂无流水'), findsOneWidget);
      expect(find.byType(TxListTile), findsNothing);
    });
  });

  group('洞察页预算卡片点击进入（二十六期 F3）', () {
    testWidgets('点预算卡片进入预算流水页', (tester) async {
      await register();
      final foodId = await createCategory('饮食');
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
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

      expect(find.byType(BudgetCard), findsOneWidget);
      await tester.tap(find.byType(BudgetCard));
      await tester.pumpAndSettle();

      expect(find.byType(BudgetTransactionsScreen), findsOneWidget);
    });
  });

  group('洞察页响应式刷新（二十七期 F3）', () {
    testWidgets('新增流水后总览即时刷新（无需切页/重进）', (tester) async {
      await register();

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

      // 初始无收支：总览「支出」不是 ¥1.00。
      expect(find.text('¥1.00'), findsNothing);

      // 模拟在记账页新增一笔 ¥1.00 支出。
      final now = DateTime.now();
      await addExpense(100, datetime: DateTime(now.year, now.month, 5, 12));
      await tester.pumpAndSettle();

      // 停留在洞察页，图表/总览应随流水变更即时重算。
      expect(find.text('¥1.00'), findsWidgets);
    });
  });
}
