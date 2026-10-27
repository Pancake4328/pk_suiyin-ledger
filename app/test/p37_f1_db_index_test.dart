import 'dart:io';

import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/category_aggregator.dart';
import 'package:suiyin_ledger/src/shared/money_aggregator.dart';
import 'package:suiyin_ledger/src/shared/trend_aggregator.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F1：索引存在性 + SQL 侧范围过滤的**口径一致性**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catId;
  late int incomeCatId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.attachments).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('u', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.load();
    accountId = (await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      initialBalance: 100000000, // 留足余额，避免被余额非负校验拦住
    )).id;
    final cats = container.read(categoriesControllerProvider.notifier);
    catId = (await cats.create(
            journalId: journalId, name: '餐饮', type: 'expense'))
        .id;
    incomeCatId = (await cats.create(
            journalId: journalId, name: '工资', type: 'income'))
        .id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> add(int amount, DateTime at, {String type = 'expense'}) async {
    await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          categoryId: type == 'income' ? incomeCatId : catId,
          datetime: at,
        );
  }

  Future<List<String>> indexNames() async {
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type='index'")
        .get();
    return rows.map((QueryRow r) => r.read<String>('name')).toList();
  }

  test('schemaVersion 12：关键索引全部建好', () async {
    final names = await indexNames();
    for (final expected in [
      // 既有（drift @TableIndex）
      'idx_tx_journal_dt',
      'idx_tx_category',
      'idx_tx_account',
      // 三十七期新增
      'idx_tx_journal_cat_dt',
      'idx_tx_journal_account_dt',
      'idx_tx_journal_type_dt',
      'idx_tx_tags_tx',
      'idx_tx_tags_tag',
      'idx_budget_cats_budget',
      'idx_budget_cats_category',
      'idx_attach_tx',
    ]) {
      expect(names, contains(expected), reason: '缺少索引 $expected');
    }
    expect(db.schemaVersion, 12);
  });

  test('查询计划命中复合索引（不再全表扫描 + 临时排序）', () async {
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN '
          'SELECT * FROM transactions WHERE journal_id = 1 '
          'AND datetime BETWEEN 100 AND 200 ORDER BY datetime DESC',
        )
        .get();
    final detail = plan.map((r) => r.read<String>('detail')).join('\n');
    expect(detail.contains('USING INDEX idx_tx_journal_dt'), isTrue,
        reason: '查询计划未使用索引：\n$detail');
  });

  group('SQL 下推后的口径与旧实现逐项一致（边界含端点）', () {
    final start = DateTime(2026, 3, 1);
    final end = DateTime(2026, 3, 31);

    setUp(() async {
      // 边界：start 前一天 / 恰在 start / 区间内 / 恰在 end / end 后一天
      await add(1, DateTime(2026, 2, 28));
      await add(10, DateTime(2026, 3, 1));
      await add(100, DateTime(2026, 3, 15));
      await add(1000, DateTime(2026, 3, 31));
      await add(10000, DateTime(2026, 4, 1));
      await add(5000, DateTime(2026, 3, 20), type: 'income');
    });

    test('MoneyAggregator：区间两端都含', () async {
      final sums = await MoneyAggregator.sumByType(db,
          journalId: journalId, start: start, end: end);
      expect(sums['expense'], 10 + 100 + 1000);
      expect(sums['income'], 5000);
    });

    test('TrendAggregator：日粒度桶数 = 31，合计一致', () async {
      final points = await TrendAggregator.aggregate(
        db,
        journalId: journalId,
        start: start,
        end: end,
        granularity: TrendGranularity.day,
      );
      expect(points.length, 31);
      expect(points.fold<int>(0, (s, p) => s + p.expense), 10 + 100 + 1000);
    });

    test('CategoryAggregator：分类合计一致', () async {
      final sum = await CategoryAggregator.sumByCategory(db,
          journalId: journalId, type: 'expense', start: start, end: end);
      expect(sum[catId], 10 + 100 + 1000);
    });

    test('预算周期流水：含起点、不含终点', () async {
      final rows = await BudgetsController.transactionsThisPeriod(
        db,
        journalId: journalId,
        categoryIds: [catId],
        period: BudgetPeriod.month,
        periodStart: start,
        periodEnd: DateTime(2026, 4, 1),
      );
      expect(rows.fold<int>(0, (s, r) => s + r.amount), 10 + 100 + 1000);
      expect(rows.any((r) => r.datetime == DateTime(2026, 4, 1)), isFalse,
          reason: '终点归属下一周期，不应计入');
    });
  });
}
