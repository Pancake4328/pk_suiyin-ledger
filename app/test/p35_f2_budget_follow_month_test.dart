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
import 'package:suiyin_ledger/src/features/budgets/budget_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/reports_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十五期 F2：预算随所选月联动（洞察页 / 账单页 / 预算流水页）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int categoryId;
  late BudgetsController budgets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('f2', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = (await container
            .read(accountsControllerProvider.notifier)
            .create(
              journalId: journalId,
              name: '现金',
              type: 'cash',
              initialBalance: 100000000,
            ))
        .id;
    categoryId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(journalId: journalId, name: '餐饮', type: 'expense'))
        .id;
    budgets = container.read(budgetsControllerProvider.notifier);
    // 月预算锚点 2026-01-01（每月都会出现）
    await budgets.create(
      journalId: journalId,
      period: BudgetPeriod.month,
      amount: 100000,
      periodStart: DateTime(2026, 1, 1),
    );
    await budgets.load();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> addExpense(int amount, DateTime at, {String note = '午饭'}) async {
    await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: amount,
          categoryId: categoryId,
          datetime: at,
          note: note,
        );
  }

  test('账单页口径：同一预算，参考月不同 → 已用不同（8 月 100 / 9 月 300）', () async {
    await addExpense(10000, DateTime(2026, 8, 10));
    await addExpense(30000, DateTime(2026, 9, 10));
    final list = container.read(budgetsControllerProvider);

    final aug = await LedgerBudgetUsageData.compute(
      db,
      budgets: list,
      reference: DateTime(2026, 8, 1),
    );
    final sep = await LedgerBudgetUsageData.compute(
      db,
      budgets: list,
      reference: DateTime(2026, 9, 1),
    );
    expect(aug.overallSpent, 10000, reason: '8 月只统计 8 月');
    expect(sep.overallSpent, 30000, reason: '9 月只统计 9 月');
  });

  testWidgets('预算流水页：页头区间与列表都跟随传入窗口（不再是当前月）', (tester) async {
    await addExpense(10000, DateTime(2026, 8, 10), note: '八月午饭');
    await addExpense(30000, DateTime(2026, 9, 10), note: '九月午饭');
    final b = container.read(budgetsControllerProvider).single;
    final w = BudgetsController.windowOf(b, reference: DateTime(2026, 8, 1));

    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: BudgetTransactionsScreen(budget: b, spent: 10000, window: w),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('2026-08-01'), findsOneWidget, reason: '页头应为 8 月区间');
    // 列表按天分组，条目标题取"备注 > 分类名"；窗口内只有 8 月那笔。
    expect(find.text('2026-08-10'), findsOneWidget, reason: '应只出现 8 月的日头');
    expect(find.text('2026-09-10'), findsNothing, reason: '窗口外日期不应出现');
    expect(find.text('¥100.00'), findsWidgets, reason: '应为 8 月金额');
  });

  testWidgets('洞察页：切到 8 月 / 9 月，预算卡已用与区间随之变化', (tester) async {
    await addExpense(10000, DateTime(2026, 8, 10));
    await addExpense(30000, DateTime(2026, 9, 10));

    Future<void> pumpAt(int month) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: ReportsScreen(
              key: ValueKey('reports-$month'),
              initialMonth: DateTime(2026, month, 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = const Size(1000, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await pumpAt(8);
    expect(find.textContaining('已用 ¥100.00'), findsWidgets, reason: '8 月应显示 100');
    expect(find.textContaining('区间 8/1–8/31'), findsWidgets, reason: '卡片应显示 8 月区间');

    await pumpAt(9);
    expect(find.textContaining('已用 ¥300.00'), findsWidgets, reason: '9 月应显示 300');
    expect(find.textContaining('区间 9/1–9/30'), findsWidgets, reason: '卡片应显示 9 月区间');
  });

  testWidgets('账单页：预算卡标题/金额跟随所选月', (tester) async {
    await addExpense(10000, DateTime(2026, 8, 10));
    await addExpense(30000, DateTime(2026, 9, 10));
    final list = container.read(budgetsControllerProvider);

    Future<void> pumpCard(int month) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: LedgerBudgetCard(reference: DateTime(2026, month, 1)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpCard(8);
    expect(find.text('8 月预算'), findsOneWidget);
    await pumpCard(9);
    expect(find.text('9 月预算'), findsOneWidget);
    expect(list, isNotEmpty);
  });
}
