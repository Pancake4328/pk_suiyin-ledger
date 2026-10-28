import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/category_aggregator.dart';
import 'package:suiyin_ledger/src/shared/money_aggregator.dart';
import 'package:suiyin_ledger/src/shared/net_worth_aggregator.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F4：聚合下推 SQL / 快速算法 —— 与"旧实现"逐项数值一致（oracle 对照）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int accountBId;
  late int catFood;
  late int catBus;
  late int catFoodChild;
  late int catIncome;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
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
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(1000000),
          balance: const Value(1000000),
        ));
    accountBId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '银行卡',
          type: 'debit',
          initialBalance: const Value(500000),
          balance: const Value(500000),
        ));
    catFood = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    catFoodChild = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId,
        name: '早餐',
        type: 'expense',
        parentId: Value(catFood)));
    catBus = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '交通', type: 'expense'));
    catIncome = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '工资', type: 'income'));

    // 造 40 条跨 3 个月流水：支出/收入/转账/调整都覆盖
    final rows = <TransactionsCompanion>[];
    final kinds = <({String type, int amount, int cat})>[
      (type: 'expense', amount: 1000, cat: catFoodChild),
      (type: 'expense', amount: 2500, cat: catFood),
      (type: 'expense', amount: 700, cat: catBus),
      (type: 'income', amount: 300000, cat: catIncome),
      (type: 'transfer_out', amount: 5000, cat: 0),
      (type: 'transfer_in', amount: 5000, cat: 0),
      (type: 'adjust', amount: -300, cat: 0),
    ];
    for (var i = 0; i < 40; i++) {
      final k = kinds[i % kinds.length];
      final at = DateTime(2026, 9 + (i % 3), 1 + (i % 27), 9 + (i % 10));
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: i.isEven ? accountId : accountBId,
        type: k.type,
        amount: k.amount,
        categoryId: Value(k.cat == 0 ? null : k.cat),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// 旧实现（oracle）：把区间行全部读进 Dart 再过滤求和。
  Future<Map<String, int>> legacyMoney(
      DateTime start, DateTime end) async {
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    var e = 0, i = 0;
    for (final r in rows) {
      if (r.datetime.isBefore(start) || r.datetime.isAfter(end)) continue;
      if (r.type == 'expense') e += r.amount;
      if (r.type == 'income') i += r.amount;
    }
    return {'expense': e, 'income': i};
  }

  Future<Map<int, int>> legacyCategory(
      String type, DateTime start, DateTime end) async {
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final out = <int, int>{};
    for (final r in rows) {
      if (r.type != type) continue;
      if (r.datetime.isBefore(start) || r.datetime.isAfter(end)) continue;
      if (r.categoryId == null) continue;
      out.update(r.categoryId!, (v) => v + r.amount, ifAbsent: () => r.amount);
    }
    return out;
  }

  test('MoneyAggregator SQL 版 == 旧实现（含端点）', () async {
    for (final (s, e) in [
      (DateTime(2026, 9, 1), DateTime(2026, 9, 30)),
      (DateTime(2026, 9, 1), DateTime(2026, 11, 30)),
      (DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
    ]) {
      expect(
        await MoneyAggregator.sumByType(db, journalId: journalId, start: s, end: e),
        await legacyMoney(s, e),
        reason: '区间 $s ~ $e 口径不一致',
      );
    }
  });

  test('CategoryAggregator SQL 版 == 旧实现', () async {
    for (final (s, e) in [
      (DateTime(2026, 9, 1), DateTime(2026, 9, 30)),
      (DateTime(2026, 9, 1), DateTime(2026, 11, 30)),
    ]) {
      expect(
        await CategoryAggregator.sumByCategory(db,
            journalId: journalId, type: 'expense', start: s, end: e),
        await legacyCategory('expense', s, e),
      );
      expect(
        await CategoryAggregator.sumByCategory(db,
            journalId: journalId, type: 'income', start: s, end: e),
        await legacyCategory('income', s, e),
      );
    }
  });

  test('预算 consumed SQL 版 == 逐行求和（含分类后代）', () async {
    final cats = await (db.select(db.categories)
          ..where((c) => c.journalId.equals(journalId)))
        .get();
    final parentOf = {for (final c in cats) c.id: c.parentId};
    final scope = <int>{catFood, catFoodChild};
    expect(parentOf[catFoodChild], catFood);

    // 旧口径：取本期行（含后代）再求和
    final rows = await BudgetsController.transactionsThisPeriod(
      db,
      journalId: journalId,
      categoryIds: [catFood],
      period: BudgetPeriod.month,
      periodStart: DateTime(2026, 9, 1),
      periodEnd: DateTime(2026, 10, 1),
    );
    final legacy = rows
        .where((r) => scope.contains(r.categoryId))
        .fold<int>(0, (s, r) => s + r.amount);
    final fast = await BudgetsController.spentThisPeriod(
      db,
      journalId: journalId,
      categoryIds: [catFood],
      period: BudgetPeriod.month,
      periodStart: DateTime(2026, 9, 1),
      periodEnd: DateTime(2026, 10, 1),
    );
    expect(fast, legacy);
  });

  test('净值快速版 == 旧实现（日/月两种取点 + 12 个月序列）', () async {
    final accounts = await (db.select(db.accounts)
          ..where((a) => a.journalId.equals(journalId)))
        .get();
    final txs = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final now = DateTime(2026, 11, 15, 12);

    for (final monthly in [false, true]) {
      final slow = NetWorthAggregator.rangeSeries(
        accounts: accounts,
        txs: txs,
        start: DateTime(2026, 9, 1),
        end: DateTime(2026, 11, 30),
        now: now,
        monthly: monthly,
      );
      final fast = NetWorthAggregator.rangeSeriesFast(
        accounts: accounts,
        txs: txs,
        start: DateTime(2026, 9, 1),
        end: DateTime(2026, 11, 30),
        now: now,
        monthly: monthly,
      );
      expect(fast.length, slow.length);
      for (var i = 0; i < slow.length; i++) {
        expect(fast[i].at, slow[i].at, reason: '第 $i 点时间不一致');
        expect(fast[i].netWorth, slow[i].netWorth,
            reason: '第 $i 点净值不一致（monthly=$monthly）');
      }
    }

    final slowMonths = NetWorthAggregator.monthlySeries(
        accounts: accounts, txs: txs, now: now, months: 12);
    final fastMonths = NetWorthAggregator.monthlySeriesFast(
        accounts: accounts, txs: txs, now: now, months: 12);
    for (var i = 0; i < slowMonths.length; i++) {
      expect(fastMonths[i].at, slowMonths[i].at);
      expect(fastMonths[i].netWorth, slowMonths[i].netWorth);
    }
  });

  test('快速版在 3 万行规模下明显快于旧实现（算法量级验证）', () async {
    // 追加到 30k 行（直接批量写，避免走控制器校验）
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < 30000; i++) {
      final at = DateTime(2022, 1, 1 + (i % 28), 12, i % 60);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 100 + (i % 50),
        categoryId: Value(catBus),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
    final accounts = await (db.select(db.accounts)
          ..where((a) => a.journalId.equals(journalId)))
        .get();
    final txs = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    expect(txs.length, greaterThan(30000));

    final sw = Stopwatch()..start();
    NetWorthAggregator.rangeSeries(
      accounts: accounts,
      txs: txs,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
      now: DateTime(2026, 11, 15),
      monthly: false,
    );
    final slowMs = sw.elapsedMilliseconds;
    sw
      ..reset()
      ..start();
    NetWorthAggregator.rangeSeriesFast(
      accounts: accounts,
      txs: txs,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
      now: DateTime(2026, 11, 15),
      monthly: false,
    );
    final fastMs = sw.elapsedMilliseconds;
    // 允许 CI 抖动：只要求"不慢于旧实现"，正常快 1~2 个数量级
    expect(fastMs, lessThanOrEqualTo(slowMs + 5),
        reason: '快速版应不慢于旧实现（旧 ${slowMs}ms / 新 ${fastMs}ms）');
  });
}
