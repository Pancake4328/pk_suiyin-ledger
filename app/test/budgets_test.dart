import 'dart:io';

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
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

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
    await auth.register('budget-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<int> createAccount() async {
    final accounts = container.read(accountsControllerProvider.notifier);
    final account = await accounts.create(
      journalId: journalId,
      name: '现金钱包',
      type: 'cash',
      initialBalance: 100000000,
    );
    return account.id;
  }

  Future<int> createCategory(String name) async {
    final category = await categories.create(
      journalId: journalId,
      name: name,
      type: 'expense',
    );
    return category.id;
  }

  Future<int> createSubCategory(String name, int parentId) async {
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

  Future<int> spentOn(BudgetBrief brief) =>
      BudgetsController.spentThisPeriod(
        db,
        journalId: brief.journalId,
        categoryIds: brief.categoryIds,
        period: brief.period,
        periodStart: brief.periodStart,
      );

  group('预算（M3.1）', () {
    test('创建预算（账本整体 month）出现在列表；同范围重复抛 StateError', () async {
      await register();
      final monthStart = BudgetsController.periodStartOf(BudgetPeriod.month);

      final id = await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 50000,
      );
      await budgets.load();

      expect(budgets.state.length, 1);
      final brief = budgets.state.single;
      expect(brief.id, id);
      expect(brief.categoryIds, isEmpty);
      expect(brief.isOverall, isTrue);
      expect(brief.categoryName, '账本整体');
      expect(brief.period, BudgetPeriod.month);
      expect(brief.amount, 50000);
      expect(brief.periodStart, monthStart);
      expect(brief.recurring, isTrue);

      await expectLater(
        budgets.create(
          journalId: journalId,
          period: BudgetPeriod.month,
          amount: 30000,
        ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', '同周期整体预算已存在'),
        ),
      );
    });

    test('进度阈值：60% healthy、80% warning、100% exceeded', () async {
      await register();
      final accountId = await createAccount();
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 50000,
      );
      final brief = budgets.state.single;

      await addExpense(accountId, amount: 30000);
      var spent = await spentOn(brief);
      expect(spent, 30000);
      expect(BudgetsController.statusOf(spent, brief.amount), BudgetStatus.healthy);

      await addExpense(accountId, amount: 10000);
      spent = await spentOn(brief);
      expect(spent, 40000);
      expect(BudgetsController.statusOf(spent, brief.amount), BudgetStatus.warning);

      await addExpense(accountId, amount: 10000);
      spent = await spentOn(brief);
      expect(spent, 50000);
      expect(BudgetsController.statusOf(spent, brief.amount), BudgetStatus.exceeded);
    });

    test('分类预算：仅统计该分类支出（范围过滤）', () async {
      await register();
      final accountId = await createAccount();
      final diningId = await createCategory('餐饮');
      final transportId = await createCategory('交通');
      await budgets.create(
        journalId: journalId,
        categoryIds: [diningId],
        period: BudgetPeriod.month,
        amount: 20000,
      );
      final brief = budgets.state.single;
      expect(brief.categoryName, '餐饮');

      await addExpense(accountId, categoryId: diningId, amount: 12000);
      await addExpense(accountId, categoryId: transportId, amount: 10000);

      final spent = await spentOn(brief);
      expect(spent, 12000);
      expect(BudgetsController.statusOf(spent, brief.amount), BudgetStatus.healthy);
    });

    test('季度预算：仅统计 periodStart 起 3 个月内支出', () async {
      await register();
      final accountId = await createAccount();
      final now = DateTime.now();
      final outside = DateTime(now.year, now.month - 3, 20, 12);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.quarter,
        amount: 100000,
      );
      final brief = budgets.state.single;
      expect(brief.periodStart, BudgetsController.periodStartOf(BudgetPeriod.quarter));

      await addExpense(accountId, amount: 5000, datetime: outside);
      await addExpense(accountId, amount: 20000, datetime: now);

      final spent = await spentOn(brief);
      expect(spent, 20000);
    });

    test('更新金额后状态重算；周期变更重置 periodStart；删除后列表消失', () async {
      await register();
      final accountId = await createAccount();
      await addExpense(accountId, amount: 30000);
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 60000,
      );
      final brief = budgets.state.single;
      expect(BudgetsController.statusOf(30000, brief.amount), BudgetStatus.healthy);

      await budgets.update(brief.id, amount: 35000);
      await budgets.load();
      expect(budgets.state.single.amount, 35000);
      expect(
        BudgetsController.statusOf(30000, budgets.state.single.amount),
        BudgetStatus.warning,
      );

      await budgets.update(brief.id, period: BudgetPeriod.year);
      final updated = budgets.state.single;
      expect(updated.period, BudgetPeriod.year);
      expect(updated.periodStart, BudgetsController.periodStartOf(BudgetPeriod.year));

      await budgets.delete(brief.id);
      await budgets.load();
      expect(budgets.state, isEmpty);
      expect(await spentOn(updated), 30000);
    });

    test('金额校验（<=0/超9位）与已删除分类展示', () async {
      await register();
      final diningId = await createCategory('餐饮');

      await expectLater(
        budgets.create(
          journalId: journalId,
          period: BudgetPeriod.month,
          amount: 0,
        ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', '预算金额必须大于0'),
        ),
      );
      await expectLater(
        budgets.create(
          journalId: journalId,
          period: BudgetPeriod.month,
          amount: 1000000000,
        ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', '预算金额过大'),
        ),
      );

      await budgets.create(
        journalId: journalId,
        categoryIds: [diningId],
        period: BudgetPeriod.month,
        amount: 20000,
      );
      await categories.delete(diningId);
      await budgets.load();
      expect(budgets.state.single.categoryName, '已删分类');
    });
  });

  group('预算消耗口径（二十五期 F1：祖先包含后代）', () {
    test('父预算含全部后代；子预算含自身与其子级；三级仅自身', () async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食'); // 一级
      final milkTeaId = await createSubCategory('奶茶', foodId); // 二级
      final mixueId = await createSubCategory('蜜雪冰城', milkTeaId); // 三级
      final trafficId = await createCategory('交通'); // 一级（无关）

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
      await budgets.create(
        journalId: journalId,
        categoryIds: [mixueId],
        period: BudgetPeriod.month,
        amount: 20000,
      );
      await budgets.load();

      final foodBrief =
          budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));
      final milkBrief =
          budgets.state.firstWhere((b) => b.categoryIds.contains(milkTeaId));
      final mixueBrief =
          budgets.state.firstWhere((b) => b.categoryIds.contains(mixueId));

      await addExpense(accountId, categoryId: mixueId, amount: 100);
      await addExpense(accountId, categoryId: milkTeaId, amount: 50);
      await addExpense(accountId, categoryId: foodId, amount: 30);
      await addExpense(accountId, categoryId: trafficId, amount: 999);

      // 父：自身 30 + 二级 50 + 三级 100 = 180（不含无关的交通 999）
      expect(await spentOn(foodBrief), 180);
      // 子：自身 50 + 三级 100 = 150（不含父的 30）
      expect(await spentOn(milkBrief), 150);
      // 三级：仅自身 100
      expect(await spentOn(mixueBrief), 100);
    });

    test('整体预算仍为周期内全部支出；无分类归属支出不计入分类预算', () async {
      await register();
      final accountId = await createAccount();
      final foodId = await createCategory('饮食');
      final milkTeaId = await createSubCategory('奶茶', foodId);

      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000, // 整体
      );
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 60000, // 分类
      );
      await budgets.load();

      final overall = budgets.state.firstWhere((b) => b.isOverall);
      final category =
          budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));

      await addExpense(accountId, amount: 70); // 无分类归属
      await addExpense(accountId, categoryId: milkTeaId, amount: 30);

      // 整体 = 全部支出（70 + 30）
      expect(await spentOn(overall), 100);
      // 分类 = 食品及其后代，无分类的 70 不计入
      expect(await spentOn(category), 30);
    });

    test('空周期：分类与整体预算消耗均为 0', () async {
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

      final overall = budgets.state.firstWhere((b) => b.isOverall);
      final category =
          budgets.state.firstWhere((b) => b.categoryIds.contains(foodId));

      // 仅上上月支出，落在当前周期之外。
      final now = DateTime.now();
      final outside = DateTime(now.year, now.month - 2, 15, 12);
      await addExpense(accountId, categoryId: foodId, amount: 500,
          datetime: outside);

      expect(await spentOn(overall), 0);
      expect(await spentOn(category), 0);
    });
  });
}