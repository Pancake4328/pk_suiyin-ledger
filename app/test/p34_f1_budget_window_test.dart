import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/reports_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十四期 F1：预算统计窗口（循环预算随时间滚动、非循环用自定义区间）+ 历史预算分组。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  BudgetBrief brief({
    required BudgetPeriod period,
    required DateTime periodStart,
    bool recurring = true,
    DateTime? endDate,
    int amount = 10000,
    List<int> categoryIds = const [],
  }) =>
      BudgetBrief(
        id: 1,
        journalId: 1,
        categoryIds: categoryIds,
        categoryName: '账本整体',
        period: period,
        amount: amount,
        periodStart: periodStart,
        recurring: recurring,
        sort: 0,
        endDate: endDate,
      );

  group('窗口口径：循环预算按自然周期滚动（三十四期 F1）', () {
    test('月预算：9 月建的，10 月看到的是 10/1–11/1（自动清零）', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 9, 1)),
        reference: DateTime(2026, 10, 15),
      );
      expect(w.start, DateTime(2026, 10, 1));
      expect(w.end, DateTime(2026, 11, 1));
      expect(w.active, isTrue);
    });

    test('月预算：同月内窗口不变', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 9, 1)),
        reference: DateTime(2026, 9, 15),
      );
      expect(w.start, DateTime(2026, 9, 1));
      expect(w.end, DateTime(2026, 10, 1));
    });

    test('月预算：跨年也能正确滚动（12 月锚 → 次年 2 月）', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 12, 1)),
        reference: DateTime(2027, 2, 10),
      );
      expect(w.start, DateTime(2027, 2, 1));
      expect(w.end, DateTime(2027, 3, 1));
    });

    test('季预算：7 月锚 → 11 月落在 10/1–次年 1/1', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.quarter, periodStart: DateTime(2026, 7, 1)),
        reference: DateTime(2026, 11, 5),
      );
      expect(w.start, DateTime(2026, 10, 1));
      expect(w.end, DateTime(2027, 1, 1));
    });

    test('年预算：2025 锚 → 2026 年看到的是 2026/1/1–2027/1/1', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.year, periodStart: DateTime(2025, 1, 1)),
        reference: DateTime(2026, 5, 20),
      );
      expect(w.start, DateTime(2026, 1, 1));
      expect(w.end, DateTime(2027, 1, 1));
    });

    test('未来锚点：尚未开始的预算不滚动，状态为未激活', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 12, 1)),
        reference: DateTime(2026, 10, 15),
      );
      expect(w.start, DateTime(2026, 12, 1));
      expect(w.end, DateTime(2027, 1, 1));
      expect(w.active, isFalse);
    });

    test('半开区间：周期终点那一刻已属于下一段', () {
      final w = BudgetsController.windowOf(
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 10, 1)),
        reference: DateTime(2026, 11, 1),
      );
      expect(w.start, DateTime(2026, 11, 1));
      expect(w.end, DateTime(2026, 12, 1));
    });
  });

  group('窗口口径：非循环预算用固定自定义区间（D2=C）', () {
    test('结束日期含当天：8/10–9/9 → 窗口 8/10–9/10', () {
      final w = BudgetsController.windowOf(
        brief(
          period: BudgetPeriod.month,
          periodStart: DateTime(2026, 8, 10),
          recurring: false,
          endDate: DateTime(2026, 9, 9),
        ),
        reference: DateTime(2026, 9, 9, 23, 59),
      );
      expect(w.start, DateTime(2026, 8, 10));
      expect(w.end, DateTime(2026, 9, 10));
      expect(w.active, isTrue);
    });

    test('过期后不再激活（进入历史预算）', () {
      final w = BudgetsController.windowOf(
        brief(
          period: BudgetPeriod.month,
          periodStart: DateTime(2026, 8, 10),
          recurring: false,
          endDate: DateTime(2026, 9, 9),
        ),
        reference: DateTime(2026, 10, 1),
      );
      expect(w.active, isFalse);
    });

    test('未开始前不激活', () {
      final w = BudgetsController.windowOf(
        brief(
          period: BudgetPeriod.month,
          periodStart: DateTime(2026, 12, 1),
          recurring: false,
          endDate: DateTime(2026, 12, 31),
        ),
        reference: DateTime(2026, 10, 1),
      );
      expect(w.active, isFalse);
    });
  });

  group('统计口径：跨月只算当前窗口（真实库）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late JournalsController journals;
    late CategoriesController categories;
    late TransactionsController transactions;
    late BudgetsController budgets;
    late int journalId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      await db.delete(db.budgets).go();
      await db.delete(db.transactions).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      journals = container.read(journalsControllerProvider.notifier);
      categories = container.read(categoriesControllerProvider.notifier);
      transactions = container.read(transactionsControllerProvider.notifier);
      budgets = container.read(budgetsControllerProvider.notifier);
      await container.read(authControllerProvider.notifier).register('u', 'pw123');
      await journals.load();
      journalId = journals.currentJournalId!;
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<int> account() async {
      final a = await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '现金',
            type: 'cash',
            initialBalance: 100000000,
          );
      return a.id;
    }

    Future<int> expense(
      int accountId,
      int amount,
      DateTime at, {
      int? categoryId,
    }) async {
      final tx = await transactions.add(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: amount,
        categoryId: categoryId,
        datetime: at,
      );
      return tx.id;
    }

    test('9 月建的月预算，10 月只统计 10 月流水（不再带上 9 月）', () async {
      final acc = await account();
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
        periodStart: DateTime(2026, 9, 1),
      );
      await budgets.load();
      final b = budgets.state.single;

      await expense(acc, 10000, DateTime(2026, 9, 20)); // 9 月
      await expense(acc, 30000, DateTime(2026, 10, 5)); // 10 月

      final oct = BudgetsController.windowOf(b, reference: DateTime(2026, 10, 15));
      final spentOct = await BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: oct.start,
        periodEnd: oct.end,
      );
      expect(spentOct, 30000, reason: '10 月只应统计 10 月那笔');

      final sep = BudgetsController.windowOf(b, reference: DateTime(2026, 9, 25));
      final spentSep = await BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: sep.start,
        periodEnd: sep.end,
      );
      expect(spentSep, 10000, reason: '9 月窗口只统计 9 月那笔');
    });

    test('非循环预算：只统计 [开始, 结束] 区间内流水', () async {
      final acc = await account();
      final cat = await categories.create(
        journalId: journalId,
        name: '旅行',
        type: 'expense',
      );
      final id = await budgets.create(
        journalId: journalId,
        categoryIds: [cat.id],
        period: BudgetPeriod.month,
        amount: 50000,
        recurring: false,
        periodStart: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 9, 9),
      );
      await budgets.load();
      final b = budgets.state.firstWhere((e) => e.id == id);

      await expense(acc, 20000, DateTime(2026, 8, 11), categoryId: cat.id);
      await expense(acc, 5000, DateTime(2026, 9, 9, 23, 59), categoryId: cat.id);
      await expense(acc, 7000, DateTime(2026, 9, 10), categoryId: cat.id); // 区间外

      final w = BudgetsController.windowOf(b, reference: DateTime(2026, 9, 1));
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: w.start,
        periodEnd: w.end,
      );
      expect(spent, 25000, reason: '结束日期当天 23:59 仍计入，次日起不计');
    });
  });

  group('洞察页：历史预算分组（D2=C）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late JournalsController journals;
    late CategoriesController categories;
    late BudgetsController budgets;
    late int journalId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      await db.delete(db.budgets).go();
      await db.delete(db.transactions).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      journals = container.read(journalsControllerProvider.notifier);
      categories = container.read(categoriesControllerProvider.notifier);
      budgets = container.read(budgetsControllerProvider.notifier);
      await container.read(authControllerProvider.notifier).register('u', 'pw123');
      await journals.load();
      journalId = journals.currentJournalId!;
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('过期的非循环预算进入「历史预算」并标「已结束」', (tester) async {
      final cat = await categories.create(
        journalId: journalId,
        name: '旅行',
        type: 'expense',
      );
      // 进行中：月度循环（今天所在的月）
      await budgets.create(
        journalId: journalId,
        period: BudgetPeriod.month,
        amount: 100000,
      );
      // 已结束：非循环（2026-01-10 ~ 2026-02-09）
      await budgets.create(
        journalId: journalId,
        categoryIds: [cat.id],
        period: BudgetPeriod.month,
        amount: 30000,
        recurring: false,
        periodStart: DateTime(2026, 1, 10),
        endDate: DateTime(2026, 2, 9),
      );
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 4000);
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

      expect(find.text('历史预算（1）'), findsOneWidget);
      expect(find.text('已结束'), findsOneWidget);
      // 进行中的整体预算仍在主区（不出现「已结束」）
      expect(find.text('账本整体预算（月）'), findsOneWidget);
    });
  });
}
