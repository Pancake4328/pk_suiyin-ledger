import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/budgets/budgets_controller.dart';
import 'package:bookkeeping_app/src/features/budgets/budgets_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/reports/budget_vs_actual_chart.dart';
import 'package:bookkeeping_app/src/features/reports/year_compare_chart.dart';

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
    budgets = container.read(budgetsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('charts-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<int> createAccount() async {
    final accounts = container.read(accountsControllerProvider.notifier);
    final account = await accounts.create(
      journalId: journalId,
      name: '现金钱包',
      type: 'cash',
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

  Future<void> insertTx(
    int accountId, {
    int? categoryId,
    required String type,
    required int amount,
    required DateTime datetime,
  }) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          categoryId: Value(categoryId),
          datetime: datetime,
          createdAt: datetime,
          updatedAt: datetime,
        ));
  }

  Future<YearCompareData> yearCompare(int startYear, int endYear) =>
      YearCompareData.compute(
        db,
        journalId: journalId,
        startYear: startYear,
        endYear: endYear,
      );

  group('年度对比（M2.5）', () {
    test('2025/2026 各月分桶正确，总支出今年=去年=30000 → 增减 0%', () async {
      await register();
      final accountId = await createAccount();
      await insertTx(accountId, type: 'expense', amount: 10000, datetime: DateTime(2025, 8, 15, 12));
      await insertTx(accountId, type: 'expense', amount: 20000, datetime: DateTime(2025, 12, 15, 12));
      await insertTx(accountId, type: 'expense', amount: 30000, datetime: DateTime(2026, 8, 15, 12));

      final data = await yearCompare(2025, 2026);

      expect(data.points.length, 24);
      expect(data.pointOf(2026, 8)?.expense, 30000);
      expect(data.pointOf(2025, 8)?.expense, 10000);
      expect(data.pointOf(2025, 12)?.expense, 20000);
      expect(data.pointOf(2026, 7)?.expense, 0);
      expect(data.totalExpenseThisYear, 30000);
      expect(data.totalExpensePrevYear, 30000);
      expect(data.changePercent, 0);
    });

    test('去年无支出时增减百分比为 null（空态标志 hasData=false）', () async {
      await register();
      final accountId = await createAccount();
      final data = await yearCompare(2025, 2026);
      expect(data.hasData, isFalse);
      expect(data.changePercent, isNull);
      await insertTx(accountId, type: 'expense', amount: 100, datetime: DateTime(2026, 1, 10, 12));
      final withData = await yearCompare(2025, 2026);
      expect(withData.hasData, isTrue);
      expect(withData.changePercent, isNull);
    });
  });

  group('预算 vs 实际（M2.5）', () {
    test('未配置预算时数据为空 → 空态标志 true', () async {
      await register();
      final data = await BudgetVsActualData.compute(
        db,
        journalId: journalId,
        budgets: budgets.state,
      );
      expect(data.items, isEmpty);
      expect(data.isEmpty, isTrue);
    });

    test('整体月预算 50000 + 支出 30000 → 该条 spent=30000', () async {
      await register();
      final accountId = await createAccount();
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 50000,
      );
      await insertTx(
        accountId,
        type: 'expense',
        amount: 30000,
        datetime: DateTime.now(),
      );

      final data = await BudgetVsActualData.compute(
        db,
        journalId: journalId,
        budgets: budgets.state,
      );
      expect(data.items.length, 1);
      expect(data.items.single.budget.amount, 50000);
      expect(data.items.single.spent, 30000);
    });

    test('分类预算：餐饮预算 20000 仅计入餐饮支出 12000（非餐饮不计入）', () async {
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
      await insertTx(
        accountId,
        categoryId: diningId,
        type: 'expense',
        amount: 12000,
        datetime: DateTime.now(),
      );
      await insertTx(
        accountId,
        categoryId: transportId,
        type: 'expense',
        amount: 10000,
        datetime: DateTime.now(),
      );

      final data = await BudgetVsActualData.compute(
        db,
        journalId: journalId,
        budgets: budgets.state,
      );
      expect(data.items.length, 1);
      expect(data.items.single.budget.categoryName, '餐饮');
      expect(data.items.single.spent, 12000);
    });
  });
}