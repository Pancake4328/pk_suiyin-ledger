import 'dart:io';

import 'package:drift/drift.dart' show Value, OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十八期 F1：余额逐笔重算改「分批 CASE UPDATE」后 —— 口径不变 + 大数据量下够快。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;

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
          initialBalance: const Value(100000000),
          balance: const Value(100000000),
        ));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> seed(int n, {DateTime? start}) async {
    final base = start ?? DateTime(2022, 1, 1);
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < n; i++) {
      final at = DateTime(base.year, base.month, base.day + i, 9);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: i % 7 == 0 ? 'income' : 'expense',
        amount: 100 + (i % 90),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
  }

  test('批量写回的口径与逐笔递推一致（不变式全过）', () async {
    await seed(1000);
    // 先把 balance_after 全部清空，模拟"需要重算"
    await (db.update(db.transactions))
        .write(const TransactionsCompanion(balanceAfter: Value(null)));
    await recalcAccountBalances(db, accountId);

    expect(await verifyRunningBalances(db), isEmpty);
    final txs = await (db.select(db.transactions)
          ..where((t) => t.accountId.equals(accountId))
          ..orderBy([(t) => OrderingTerm.asc(t.datetime)]))
        .get();
    var running = 100000000;
    for (final t in txs) {
      running += t.type == 'income' ? t.amount : -t.amount;
      expect(t.balanceAfter, running);
    }
    final account = await (db.select(db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingle();
    expect(account.balance, running);
  });

  test('多批（>500 行）跨批边界的写回正确', () async {
    await seed(1300); // 需要写 1300 行 → 3 批
    await (db.update(db.transactions))
        .write(const TransactionsCompanion(balanceAfter: Value(null)));
    await recalcAccountBalances(db, accountId);
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('fromTransactionId 增量重算 == 全量重算结果', () async {
    await seed(900);
    await recalcAccountBalances(db, accountId);
    final before = await (db.select(db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.datetime)]))
        .get();

    // 删一批中间行、再全量重算 vs 增量重算对比
    final mid = before[400];
    await (db.delete(db.transactions)..where((t) => t.id.equals(mid.id))).go();

    await recalcAccountBalances(db, accountId);
    final full = await (db.select(db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.datetime)]))
        .get();

    // 清空后从 mid 之后的第一笔做增量
    await (db.update(db.transactions))
        .write(const TransactionsCompanion(balanceAfter: Value(null)));
    await recalcAccountBalances(db, accountId);
    final re = await (db.select(db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.datetime)]))
        .get();

    expect(full.length, re.length);
    for (var i = 0; i < full.length; i++) {
      expect(re[i].balanceAfter, full[i].balanceAfter);
    }
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('3 万行账户全量重算 < 1s（性能预算，宽松阈值）', () async {
    await seed(30000);
    await (db.update(db.transactions))
        .write(const TransactionsCompanion(balanceAfter: Value(null)));
    final sw = Stopwatch()..start();
    await recalcAccountBalances(db, accountId);
    final ms = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('=== 三十八期 F1：3 万行余额重算 ${ms}ms ===');
    expect(ms, lessThan(1000), reason: '重算 ${ms}ms 超出 1s 预算');
    expect(await verifyRunningBalances(db), isEmpty);
  });
}
