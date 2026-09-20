import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/shared/net_worth_aggregator.dart';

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
  late int journalId;
  late int accountId;

  setUp(() async {
    db = AppDatabase.forTesting();
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: 1,
          name: '默认账本',
          createdAt: DateTime.now(),
        ));
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '储蓄卡',
          type: 'savings',
          initialBalance: const Value(100000), // 1000.00 元
          balance: const Value(100000),
        ));
  });

  tearDown(() async {
    await db.close();
  });

  /// 插入流水并重算账户余额（与线上 recalcAccountBalance 行为一致）
  Future<void> addTx(String type, int amount, DateTime dt) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          datetime: dt,
          createdAt: dt,
          updatedAt: dt,
        ));
    await recalcAccountBalances(db, accountId);
  }

  test('deltaOf 与 balance_calculator 口径一致', () {
    expect(NetWorthAggregator.deltaOf('expense', 500), -500);
    expect(NetWorthAggregator.deltaOf('transfer_out', 500), -500);
    expect(NetWorthAggregator.deltaOf('income', 500), 500);
    expect(NetWorthAggregator.deltaOf('transfer_in', 500), 500);
    expect(NetWorthAggregator.deltaOf('adjust', -500), -500);
    expect(NetWorthAggregator.deltaOf('unknown', 500), 0);
  });

  test('无流水时净值为账户初始余额合计', () async {
    final accounts = await db.select(db.accounts).get();
    final txs = await db.select(db.transactions).get();
    expect(NetWorthAggregator.currentTotal(accounts), 100000);
    final series = NetWorthAggregator.monthlySeries(
      accounts: accounts,
      txs: txs,
      now: DateTime(2026, 9, 14),
      months: 3,
    );
    expect(series.length, 3);
    for (final p in series) {
      expect(p.netWorth, 100000);
    }
  });

  test('逐月反向推导：各月末净资产与手算一致', () async {
    final now = DateTime(2026, 9, 14, 10);
    // 7 月：支出 200.00
    await addTx('expense', 20000, DateTime(2026, 7, 20, 10));
    // 8 月：收入 500.00 + 支出 100.00
    await addTx('income', 50000, DateTime(2026, 8, 5, 10));
    await addTx('expense', 10000, DateTime(2026, 8, 25, 10));
    // 9 月：支出 50.00
    await addTx('expense', 5000, DateTime(2026, 9, 10, 10));
    final accounts = await db.select(db.accounts).get();
    final txs = await db.select(db.transactions).get();

    // 当前净资产 = 1000.00 - 200 - 100 + 500 - 50 = 1150.00 元
    expect(NetWorthAggregator.currentTotal(accounts),
        100000 - 20000 - 10000 + 50000 - 5000);

    final series = NetWorthAggregator.monthlySeries(
      accounts: accounts,
      txs: txs,
      now: now,
      months: 3,
    );
    // 7 月末：1000.00 - 200 = 800.00 → 80000 分
    expect(series[0].netWorth, 80000);
    // 8 月末：800.00 + 500 - 100 = 1200.00 → 120000 分
    expect(series[1].netWorth, 120000);
    // 9 月（当前）：1150.00 → 115000 分
    expect(series[2].netWorth, 115000);
    // 最新一点必须等于当前总资产
    expect(series.last.netWorth, NetWorthAggregator.currentTotal(accounts));
  });

  test('含 adjust（正/负）与单腿转账', () async {
    final now = DateTime(2026, 9, 14, 10);
    await addTx('adjust', -30000, DateTime(2026, 6, 1, 9)); // 调减 300.00
    await addTx('adjust', 10000, DateTime(2026, 7, 1, 9)); // 调增 100.00
    await addTx('transfer_out', 20000, DateTime(2026, 8, 1, 9)); // 单腿转出 200.00

    final accounts = await db.select(db.accounts).get();
    final txs = await db.select(db.transactions).get();
    // 1000.00 - 300 + 100 - 200 = 600.00 元
    expect(NetWorthAggregator.currentTotal(accounts), 60000);
    // 取 5 个月（5~9 月），首点为 6 月前（5 月末），即全部调整前 = 1000.00 元
    final series = NetWorthAggregator.monthlySeries(
      accounts: accounts,
      txs: txs,
      now: now,
      months: 5,
    );
    expect(series.last.netWorth, 60000); // 与当前一致
    expect(series.first.netWorth, 60000 + 30000 + (-10000) + 20000); // 6 月前
  });

  /// 插入一个账户并返回其 id
  Future<int> addAccount(String name, String type, int balance) {
    return db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: name,
          type: type,
          initialBalance: Value(balance),
          balance: Value(balance),
        ));
  }

  test('breakdown：两张借记 + 一张信用卡（负余额）分解正确', () async {
    await addAccount('借记二', 'savings', 30000);
    await addAccount('信用卡', 'credit', -50000);
    final accounts = await db.select(db.accounts).get();

    final bd = NetWorthAggregator.breakdown(accounts);
    expect(bd.assets, 100000 + 30000); // 两张借记余额之和
    expect(bd.debts, 50000); // |信用卡余额|
    expect(bd.net, NetWorthAggregator.currentTotal(accounts));
    expect(bd.net, 80000); // 130000 - 50000
    expect(bd.net, bd.assets - bd.debts);
  });

  test('breakdown：信用卡正余额（溢缴）时净值仍等于 Σ balance', () async {
    await addAccount('信用卡', 'credit', 20000); // 溢缴 +200.00
    final accounts = await db.select(db.accounts).get();

    final bd = NetWorthAggregator.breakdown(accounts);
    expect(bd.assets, 100000);
    expect(bd.debts, 20000);
    // 净值是唯一权威口径：Σ balance = 100000 + 20000
    expect(bd.net, NetWorthAggregator.currentTotal(accounts));
    expect(bd.net, 120000);
  });
}
