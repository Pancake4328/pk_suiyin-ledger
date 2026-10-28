import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/stats_service.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/category_aggregator.dart';
import 'package:suiyin_ledger/src/shared/money_aggregator.dart';
import 'package:suiyin_ledger/src/shared/net_worth_aggregator.dart';
import 'package:suiyin_ledger/src/shared/tx_pager.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F6：**性能预算护栏**。
///
/// 基准库：3 万条流水（4.5 年 × 每月约 550 条，对应"每月四五百条、四五年"的真实规模）。
/// 阈值刻意取**宽松值**（CI 抖动容忍），只拦"数量级回退"（例如有人把全量加载加回来）。
/// 实测值同时打印，便于回填文档。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  // 宽松阈值（毫秒）
  const budgetLoadInitial = 2500;
  const budgetByMonth = 600;
  const budgetPagerPage = 800;
  const budgetMoneyAgg = 600;
  const budgetCategoryAgg = 600;
  const budgetStatsLoad = 2500;
  const budgetNetWorthFast = 1200;
  const budgetLatest = 400;

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catExpense;
  late int catIncome;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('bench', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(50000000),
          balance: const Value(50000000),
        ));
    catExpense = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    catIncome = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '工资', type: 'income'));

    // 3 万条：2022-01 ~ 2026-06，每月 550 条（真实规模）
    const total = 30000;
    const perMonth = 550;
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < total; i++) {
      final monthIndex = i ~/ perMonth; // 0..54
      final year = 2022 + monthIndex ~/ 12;
      final month = 1 + monthIndex % 12;
      final day = 1 + (i % 27);
      final at = DateTime(year, month, day, 8 + (i % 12), i % 60);
      final isIncome = i % 17 == 0;
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: isIncome ? 'income' : 'expense',
        amount: isIncome ? 800000 : 1000 + (i % 5000),
        categoryId: Value(isIncome ? catIncome : catExpense),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
    final count = await db.select(db.transactions).get();
    expect(count.length, total, reason: '基准库必须是 3 万条');
  });

  tearDownAll(() async {
    container.dispose();
    await db.close();
  });

  int msOf(Stopwatch sw) => sw.elapsedMilliseconds;

  final measured = <String, int>{};

  test('首屏 loadInitial 不随数据量线性增长（只取 300 条 ∪ 当月）', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    final sw = Stopwatch()..start();
    await c.loadInitial(limit: 300, now: DateTime(2026, 6, 15));
    final ms = msOf(sw);
    measured['loadInitial(300)'] = ms;
    final state = container.read(transactionsControllerProvider);
    expect(state.length, lessThanOrEqualTo(900),
        reason: '首屏内存行数应受 limit/当月约束，不应是全量 3 万');
    expect(ms, lessThan(budgetLoadInitial),
        reason: '首屏加载 ${ms}ms 超出预算 ${budgetLoadInitial}ms');
  });

  test('账单页按月首屏 200 条（走（journal,datetime）索引）', () async {
    final sw = Stopwatch()..start();
    final rows = await TxQueryService.byMonth(
      db,
      journalId: journalId,
      month: DateTime(2026, 6),
      limit: 200,
    );
    final ms = msOf(sw);
    measured['byMonth(200)'] = ms;
    expect(rows.length, 200);
    expect(ms, lessThan(budgetByMonth), reason: '按月查询 ${ms}ms 超预算');
  });

  test('分页翻页（keyset）单页成本稳定', () async {
    final pager = pagerForQuery(db, journalId: journalId, pageSize: 200);
    final sw = Stopwatch()..start();
    await pager.reset();
    await pager.loadMore();
    final ms = msOf(sw);
    measured['pager 2 页'] = ms;
    expect(pager.rows.length, 400);
    expect(ms, lessThan(budgetPagerPage), reason: '翻页 ${ms}ms 超预算');
    pager.dispose();
  });

  test('洞察聚合：SQL SUM 不拉明细', () async {
    final sw = Stopwatch()..start();
    final money = await MoneyAggregator.sumByType(
      db,
      journalId: journalId,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
    );
    final moneyMs = msOf(sw);
    measured['MoneyAggregator(年)'] = moneyMs;
    expect(money['expense'], greaterThan(0));
    expect(moneyMs, lessThan(budgetMoneyAgg), reason: '月度概览 ${moneyMs}ms 超预算');

    final sw2 = Stopwatch()..start();
    final cats = await CategoryAggregator.sumByCategory(
      db,
      journalId: journalId,
      type: 'expense',
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
    );
    final catMs = msOf(sw2);
    measured['CategoryAggregator(年)'] = catMs;
    expect(cats, isNotEmpty);
    expect(catMs, lessThan(budgetCategoryAgg), reason: '分类占比 ${catMs}ms 超预算');
  });

  test('统计信息页 7 项聚合在预算内', () async {
    final sw = Stopwatch()..start();
    final snapshot = await StatsService(db).load(journalId: journalId);
    final ms = msOf(sw);
    measured['StatsService.load'] = ms;
    expect(snapshot.totalCount, 30000);
    expect(ms, lessThan(budgetStatsLoad), reason: '统计页 ${ms}ms 超预算');
  });

  test('净值趋势（日粒度，约 180 点 × 3 万行）在预算内', () async {
    final accounts = await (db.select(db.accounts)
          ..where((a) => a.journalId.equals(journalId)))
        .get();
    final txs = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final sw = Stopwatch()..start();
    final series = NetWorthAggregator.rangeSeriesFast(
      accounts: accounts,
      txs: txs,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 6, 30),
      now: DateTime(2026, 6, 30),
      monthly: false,
    );
    final ms = msOf(sw);
    measured['NetWorth fast(180点/3万行)'] = ms;
    expect(series.length, greaterThan(150));
    expect(ms, lessThan(budgetNetWorthFast), reason: '净值序列 ${ms}ms 超预算');
  });

  test('自动跳月用的"最近一条"查询很轻', () async {
    final sw = Stopwatch()..start();
    final latest = await TxQueryService.latestDatetime(db, journalId: journalId);
    final ms = msOf(sw);
    measured['latestDatetime'] = ms;
    expect(latest, isNotNull);
    expect(ms, lessThan(budgetLatest), reason: '最近一条 ${ms}ms 超预算');
  });

  test('预算消耗 SUM（含后代分类）在预算内', () async {
    final sw = Stopwatch()..start();
    final spent = await BudgetsController.spentThisPeriod(
      db,
      journalId: journalId,
      categoryIds: [catExpense],
      period: BudgetPeriod.month,
      periodStart: DateTime(2026, 6, 1),
      periodEnd: DateTime(2026, 7, 1),
    );
    final ms = msOf(sw);
    measured['spentThisPeriod'] = ms;
    expect(spent, greaterThan(0));
    expect(ms, lessThan(budgetMoneyAgg), reason: '预算消耗 ${ms}ms 超预算');
  });

  test('实测数据（回填文档用）', () {
    debugPrint('=== 三十七期 F6 性能实测（30,000 行基准库）===');
    for (final e in measured.entries) {
      debugPrint('  ${e.key}: ${e.value} ms');
    }
    expect(measured.length, greaterThanOrEqualTo(8));
  });

  test('改造前后对照（诊断用，不设阈值）', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    // ① 旧行为：全量 load（3 万行全部进内存）
    final sw1 = Stopwatch()..start();
    await c.load();
    final fullLoadMs = msOf(sw1);
    final fullRows = container.read(transactionsControllerProvider).length;

    // ② 新行为：首屏按需
    final sw2 = Stopwatch()..start();
    await c.loadInitial(limit: 300, now: DateTime(2026, 6, 15));
    final lazyLoadMs = msOf(sw2);
    final lazyRows = container.read(transactionsControllerProvider).length;

    // ③ 旧行为：净值序列逐点扫全表
    final accounts = await (db.select(db.accounts)
          ..where((a) => a.journalId.equals(journalId)))
        .get();
    final txs = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final sw3 = Stopwatch()..start();
    NetWorthAggregator.rangeSeries(
      accounts: accounts,
      txs: txs,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 6, 30),
      now: DateTime(2026, 6, 30),
      monthly: false,
    );
    final slowSeriesMs = msOf(sw3);
    final sw4 = Stopwatch()..start();
    NetWorthAggregator.rangeSeriesFast(
      accounts: accounts,
      txs: txs,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 6, 30),
      now: DateTime(2026, 6, 30),
      monthly: false,
    );
    final fastSeriesMs = msOf(sw4);

    debugPrint('=== 改造前 vs 改造后（30,000 行）===');
    debugPrint('  启动加载：全量 ${fullLoadMs}ms / $fullRows 条'
        ' → 按需 ${lazyLoadMs}ms / $lazyRows 条');
    debugPrint('  净值序列：逐点全扫 ${slowSeriesMs}ms → 后缀和+二分 ${fastSeriesMs}ms');

    expect(fullRows, 30000);
    expect(lazyRows, lessThanOrEqualTo(900));
    expect(lazyLoadMs, lessThanOrEqualTo(fullLoadMs + 20));
    expect(fastSeriesMs, lessThanOrEqualTo(slowSeriesMs + 10));
  });
}
