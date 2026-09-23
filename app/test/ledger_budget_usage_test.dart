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
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 预算展示项的四要素（额度 / 消耗 / 剩余 / 百分比）。
class UsageRow {
  const UsageRow({
    required this.id,
    required this.amount,
    required this.spent,
    required this.remaining,
    required this.ratio,
  });

  factory UsageRow.of(BudgetBrief b, int spent) => UsageRow(
        id: b.id,
        amount: b.amount,
        spent: spent,
        remaining: b.amount - spent,
        ratio: b.amount > 0 ? spent / b.amount : 0.0,
      );

  final int id;
  final int amount;
  final int spent;
  final int remaining;
  final double ratio;

  @override
  bool operator ==(Object other) =>
      other is UsageRow &&
      other.id == id &&
      other.amount == amount &&
      other.spent == spent &&
      other.remaining == remaining &&
      other.ratio == ratio;

  @override
  int get hashCode => Object.hash(id, amount, spent, remaining, ratio);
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
    await auth.register('ledger-budget-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<int> createAccount() async {
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );
    return account.id;
  }

  Future<int> createCategory(String name, {int? parentId}) async {
    final category = await categories.create(
      journalId: journalId,
      name: name,
      type: 'expense',
      parentId: parentId,
    );
    return category.id;
  }

  Future<void> addExpense(
    int accountId, {
    int? categoryId,
    required int amount,
    DateTime? datetime,
  }) async {
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: amount,
      categoryId: categoryId,
      datetime: datetime ?? DateTime.now(),
    );
  }

  /// 洞察页口径（reports_screen 的 `_buildBudgetSection` 同款）：
  /// orderedForDisplay + spentThisPeriod。
  Future<List<UsageRow>> insightRows() async {
    final ordered = BudgetsController.orderedForDisplay(budgets.state);
    final rows = <UsageRow>[];
    for (final b in ordered) {
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: b.periodStart,
      );
      rows.add(UsageRow.of(b, spent));
    }
    return rows;
  }

  /// 账单页口径：LedgerBudgetUsageData.compute（仅 month 周期）。
  Future<List<UsageRow>> ledgerRows() async {
    final data = await LedgerBudgetUsageData.compute(
      db,
      budgets: budgets.state
          .where((b) => b.period == BudgetPeriod.month)
          .toList(),
    );
    return [
      for (final item in data.items) UsageRow.of(item.budget, item.spent),
    ];
  }

  group('账单页预算口径与洞察页逐项一致（二十六期 F1）', () {
    test('父子分类并存：额度/消耗/剩余/百分比与洞察页逐项相等', () async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);
      final mixueId = await createCategory('蜜雪冰城', parentId: milkTeaId);
      final trafficId = await createCategory('交通');

      // 顺序打乱，验证账单页也按 orderedForDisplay 排（整体 → sort/id）。
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 200000, // 整体
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [milkTeaId],
        period: BudgetPeriod.month,
        amount: 50000,
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [mixueId],
        period: BudgetPeriod.month,
        amount: 20000,
      );
      await budgets.load();

      await addExpense(accountId, categoryId: mixueId, amount: 100);
      await addExpense(accountId, categoryId: milkTeaId, amount: 50);
      await addExpense(accountId, categoryId: foodId, amount: 30);
      await addExpense(accountId, categoryId: trafficId, amount: 999);
      await addExpense(accountId, amount: 70); // 无分类归属

      final ledger = await ledgerRows();
      final insight = await insightRows();

      // 顺序 + 逐项四要素完全相等。
      expect(ledger, insight);
      expect(ledger.map((r) => r.id).toList(),
          insight.map((r) => r.id).toList());

      UsageRow byId(int id) => ledger.firstWhere((r) => r.id == id);
      final foodBudget =
          budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));
      final milkBudget =
          budgets.state.firstWhere((b) => b.categoryIds.contains(milkTeaId));
      final mixueBudget =
          budgets.state.firstWhere((b) => b.categoryIds.contains(mixueId));
      final overallBudget = budgets.state.firstWhere((b) => b.isOverall);

      // 分类 = 自身 + 全部后代；无分类归属只进整体。
      expect(byId(foodBudget.id).spent, 180);
      expect(byId(milkBudget.id).spent, 150);
      expect(byId(mixueBudget.id).spent, 100);
      expect(byId(overallBudget.id).spent, 100 + 50 + 30 + 999 + 70);
      // 剩余 / 百分比同源推导。
      expect(byId(foodBudget.id).remaining, 100000 - 180);
      expect(byId(foodBudget.id).ratio, closeTo(180 / 100000, 1e-9));
      // 整体预算固定第一。
      expect(ledger.first.id, overallBudget.id);
    });

    test('整体预算：整体消耗=该周期全部支出，分类不含无分类归属；逐项一致', () async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);

      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000, // 整体
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 60000,
      );
      await budgets.load();

      await addExpense(accountId, amount: 70); // 无分类归属
      await addExpense(accountId, categoryId: milkTeaId, amount: 30);

      final ledger = await ledgerRows();
      final insight = await insightRows();
      expect(ledger, insight);

      final overall = budgets.state.firstWhere((b) => b.isOverall);
      final food = budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));
      expect(ledger.firstWhere((r) => r.id == overall.id).spent, 100);
      expect(ledger.firstWhere((r) => r.id == food.id).spent, 30);
    });

    test('空周期：分类与整体消耗均为 0，账单/洞察一致', () async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食');
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 60000,
      );
      await budgets.load();

      final now = DateTime.now();
      final outside = DateTime(now.year, now.month - 2, 15, 12);
      await addExpense(accountId, categoryId: foodId, amount: 500,
          datetime: outside);

      final ledger = await ledgerRows();
      final insight = await insightRows();
      expect(ledger, insight);
      expect(ledger.every((r) => r.spent == 0), isTrue);
      expect(ledger.every((r) => r.remaining == r.amount), isTrue);
      expect(ledger.every((r) => r.ratio == 0.0), isTrue);
    });
  });

  group('账单页预算卡渲染（二十六期 F1）', () {
    testWidgets('分类预算行展示含后代消耗；整体行展示周期全部支出', (tester) async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createCategory('奶茶', parentId: foodId);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 200000, // 整体 ¥2,000.00
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000, // ¥1,000.00
      );
      await budgets.load();
      await addExpense(accountId, categoryId: milkTeaId, amount: 180);
      await addExpense(accountId, amount: 70); // 无分类，只进整体

      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: LedgerBudgetCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 父分类 = 自身 + 子分类 = 1.80；整体 = 全部支出 = 2.50。
      expect(find.text('已用 ¥1.80 / 预算 ¥1,000.00'), findsOneWidget);
      expect(find.text('已用 ¥2.50'), findsOneWidget);
      expect(find.text('¥2,000.00'), findsOneWidget);
      expect(find.text('剩余 ¥1,997.50'), findsOneWidget);
    });
  });
}
