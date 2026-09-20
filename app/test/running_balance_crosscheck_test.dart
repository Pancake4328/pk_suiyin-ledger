import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/data/running_balance.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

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
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('crosscheck-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<Account> createAccount(String name, {int initialBalance = 0}) {
    return container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: name,
          type: 'cash',
          initialBalance: initialBalance,
        );
  }

  /// 直接落库一笔流水（绕过 controller 的余额校验，便于构造确定性数据集）；
  /// 落库后再统一调用 recalcAccountBalances 维护余额。
  Future<int> insertTx({
    required int accountId,
    required String type,
    required int amount,
    required DateTime datetime,
  }) {
    final now = DateTime.now();
    return db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          datetime: datetime,
          createdAt: now,
          updatedAt: now,
        ));
  }

  Future<Transaction> txRow(int id) async {
    return (await (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<int> accountBalance(int accountId) async {
    final row =
        await (db.select(db.accounts)..where((t) => t.id.equals(accountId)))
            .getSingle();
    return row.balance;
  }

  /// 该账户全部流水，按「时间升序、同时刻按 id 升序」——与重算口径一致。
  Future<List<Transaction>> accountTxs(int accountId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) => t.accountId.equals(accountId)))
        .get();
    rows.sort((a, b) {
      final byTime = a.datetime.compareTo(b.datetime);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return rows;
  }

  /// 全部账户的 balance_after 快照：txId -> balance_after。
  Future<Map<int, int?>> snapshotBalanceAfter() async {
    final rows = await db.select(db.transactions).get();
    return {for (final r in rows) r.id: r.balanceAfter};
  }

  /// 确定性数据集：2 个账户各 20 笔，混合类型，含同日同时刻多笔与负值 adjust。
  ///
  /// 返回值为落库后的流水 id 列表（顺序即插入顺序）。
  Future<List<int>> seedDataset(Account a, Account b) async {
    const types = ['expense', 'income', 'transfer_out', 'transfer_in', 'adjust'];
    // 故意让同一时刻出现多次：日期池中存在重复项。
    final datetimes = [
      DateTime(2026, 3, 1, 8, 0),
      DateTime(2026, 3, 1, 8, 0),
      DateTime(2026, 3, 1, 12, 30),
      DateTime(2026, 3, 2, 9, 0),
      DateTime(2026, 3, 2, 9, 0),
      DateTime(2026, 3, 3, 18, 45),
      DateTime(2026, 3, 4, 7, 15),
    ];
    final rng = Random(20260101);
    final ids = <int>[];

    for (final account in [a, b]) {
      for (var i = 0; i < 20; i++) {
        final type = types[rng.nextInt(types.length)];
        final int amount;
        if (type == 'adjust') {
          final magnitude = rng.nextInt(5000) + 1;
          amount = rng.nextInt(2) == 0 ? -magnitude : magnitude;
        } else {
          amount = rng.nextInt(9000) + 1;
        }
        final dt = datetimes[i % datetimes.length];
        ids.add(await insertTx(
          accountId: account.id,
          type: type,
          amount: amount,
          datetime: dt,
        ));
      }
    }
    return ids;
  }

  group('余额落库交叉验证与体检（二十期 F7-3）', () {
    test('交叉验证：40 笔混合数据下，落库结果与独立算法逐笔一致', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);
      await seedDataset(a, b);

      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);
      expect(await verifyRunningBalances(db), isEmpty, reason: '重算后应满足不变式');

      final mismatches = <String>[];
      for (final account in [a, b]) {
        final txs = await accountTxs(account.id);
        final actual = {for (final t in txs) t.id: t.balanceAfter};
        final expected = runningBalancesAfter(
          txs.map((t) => BalanceRow(
                id: t.id,
                datetime: t.datetime,
                type: t.type,
                amount: t.amount,
              )),
          currentBalance: await accountBalance(account.id),
        );
        expect(expected.length, txs.length, reason: '独立算法覆盖笔数应一致');
        for (final t in txs) {
          if (actual[t.id] != expected[t.id]) {
            mismatches.add(
                '账户#${account.id}(${account.name}) 流水#${t.id}(${t.type} ${t.amount} @ ${t.datetime}): '
                '落库 ${actual[t.id]} vs 独立算法 ${expected[t.id]}');
          }
        }
      }
      expect(mismatches, isEmpty, reason: mismatches.join('\n'));
    });

    test('体检器能发现人为破坏的中间笔，重算后恢复', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);
      await seedDataset(a, b);
      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);
      expect(await verifyRunningBalances(db), isEmpty);

      final txs = await accountTxs(a.id);
      final middle = txs[txs.length ~/ 2];
      await (db.update(db.transactions)..where((t) => t.id.equals(middle.id)))
          .write(const TransactionsCompanion(balanceAfter: Value(999999)));

      final problems = await verifyRunningBalances(db);
      expect(problems, isNotEmpty, reason: '人为破坏应被体检发现');
      expect(
        problems.any((p) => p.contains('流水#${middle.id}')),
        isTrue,
        reason: '错误信息应包含被破坏流水 id ${middle.id}：$problems',
      );

      await recalcAccountBalances(db, a.id);
      expect(await verifyRunningBalances(db), isEmpty, reason: '重算后应恢复');
      expect((await txRow(middle.id)).balanceAfter, isNot(999999));
    });

    test('缺值（null）也会被体检发现，回填后恢复', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);
      await seedDataset(a, b);
      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);

      final txs = await accountTxs(a.id);
      final earliest = txs.first;
      await (db.update(db.transactions)
            ..where((t) => t.id.equals(earliest.id)))
          .write(const TransactionsCompanion(balanceAfter: Value(null)));

      expect((await txRow(earliest.id)).balanceAfter, isNull);
      expect(await verifyRunningBalances(db), isNotEmpty, reason: '缺值应被发现');

      await backfillRunningBalances(db);

      expect((await txRow(earliest.id)).balanceAfter, isNotNull);
      expect(await verifyRunningBalances(db), isEmpty, reason: '回填后应恢复');
    });

    test('幂等：连续两次 recalcAccountBalances，第二次不改变任何 balance_after', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);
      await seedDataset(a, b);

      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);
      final first = await snapshotBalanceAfter();

      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);
      final second = await snapshotBalanceAfter();

      expect(second, equals(first));
    });

    test('末笔 == 账户余额（I2）在所有账户成立', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);
      await seedDataset(a, b);
      await recalcAccountBalances(db, a.id);
      await recalcAccountBalances(db, b.id);

      final accounts = await db.select(db.accounts).get();
      expect(accounts, isNotEmpty);
      for (final account in accounts) {
        final txs = await accountTxs(account.id);
        expect(txs, isNotEmpty, reason: '账户#${account.id} 应有流水');
        expect(
          txs.last.balanceAfter,
          await accountBalance(account.id),
          reason: '账户#${account.id}(${account.name}) 末笔应等于账户余额',
        );
      }
    });
  });
}
