import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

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
  late TransactionsController transactions;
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
    transactions = container.read(transactionsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('balance-user', 'pw123');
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

  Future<Transaction> txRow(int id) async {
    return (await (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<int?> balanceAfterOf(int id) async => (await txRow(id)).balanceAfter;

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

  /// 账户末笔的 balance_after（无流水返回 null）。
  Future<int?> lastBalanceAfter(int accountId) async {
    final rows = await accountTxs(accountId);
    return rows.isEmpty ? null : rows.last.balanceAfter;
  }

  /// 全部账户的 balance_after 快照：txId -> balance_after。
  Future<Map<int, int?>> snapshotBalanceAfter() async {
    final rows = await db.select(db.transactions).get();
    return {for (final r in rows) r.id: r.balanceAfter};
  }

  group('逐笔余额落库（二十期 F6-3）', () {
    test('新增末尾一笔：该笔 balance_after == 账户 balance，且更早各笔不变', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);

      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      expect(await balanceAfterOf(t1.id), 99999000);

      final t2 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 1, 2, 12),
      );

      expect(await balanceAfterOf(t2.id), 99997000);
      expect(await balanceAfterOf(t2.id), await accountBalance(account.id));
      expect(await balanceAfterOf(t1.id), 99999000, reason: '更早一笔不变');
    });

    test('新增中间一笔（日期更早）：其后各笔顺移，末笔 == 账户 balance', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);

      final later = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 10, 12),
      );
      expect(await balanceAfterOf(later.id), 99999000);

      final earlier = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 1, 5, 12),
      );

      expect(await balanceAfterOf(earlier.id), 99998000);
      expect(await balanceAfterOf(later.id), 99997000, reason: '后继笔顺移');
      expect(await lastBalanceAfter(account.id), await accountBalance(account.id));
    });

    test('编辑较早一笔金额：该笔及其后变化、其前不变，末笔 == 账户 balance', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);

      final t0 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 500,
        datetime: DateTime(2026, 1, 1, 12),
      );
      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 2, 12),
      );
      final t2 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 1, 3, 12),
      );
      expect(await balanceAfterOf(t0.id), 99999500);
      expect(await balanceAfterOf(t1.id), 99998500);
      expect(await balanceAfterOf(t2.id), 99996500);

      await transactions.update(t1.id, amount: 5000);

      expect(await balanceAfterOf(t0.id), 99999500, reason: '编辑笔之前不变');
      expect(await balanceAfterOf(t1.id), 99994500, reason: '被编辑笔更新');
      expect(await balanceAfterOf(t2.id), 99992500, reason: '其后顺移');
      expect(await lastBalanceAfter(account.id), await accountBalance(account.id));
      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('编辑并改变账户（A→B）：两侧各自重算，末笔 == 各自 balance', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);

      final a1 = await transactions.add(
        journalId: journalId,
        accountId: a.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      final a2 = await transactions.add(
        journalId: journalId,
        accountId: a.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 1, 2, 12),
      );
      final b1 = await transactions.add(
        journalId: journalId,
        accountId: b.id,
        type: 'expense',
        amount: 500,
        datetime: DateTime(2026, 1, 3, 12),
      );
      expect(await balanceAfterOf(a2.id), 99997000);

      await transactions.update(a1.id, accountId: b.id);

      // A 侧仅剩 a2，且余额回升。
      expect(await accountBalance(a.id), 99998000);
      expect(await balanceAfterOf(a2.id), 99998000);
      expect(await lastBalanceAfter(a.id), await accountBalance(a.id));

      // B 侧 a1 插到 b1 之前，b1 顺移。
      expect(await accountBalance(b.id), 49998500);
      expect(await balanceAfterOf(a1.id), 49999000);
      expect(await balanceAfterOf(b1.id), 49998500);
      expect(await lastBalanceAfter(b.id), await accountBalance(b.id));
      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('删除一笔：其后重算，末笔 == 账户 balance', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);

      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      final t2 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 1, 2, 12),
      );
      final t3 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3000,
        datetime: DateTime(2026, 1, 3, 12),
      );
      expect(await balanceAfterOf(t3.id), 99994000);

      await transactions.delete(t2.id);

      expect(await balanceAfterOf(t1.id), 99999000);
      expect(await balanceAfterOf(t3.id), 99996000, reason: '被删笔之后顺移');
      expect(await lastBalanceAfter(account.id), await accountBalance(account.id));
      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('转账：两个账户的末笔各 == 各自 balance', () async {
      await register();
      final from = await createAccount('From', initialBalance: 100000000);
      final to = await createAccount('To', initialBalance: 50000000);

      await transactions.transfer(
        journalId: journalId,
        fromAccountId: from.id,
        toAccountId: to.id,
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );

      expect(await accountBalance(from.id), 99999000);
      expect(await accountBalance(to.id), 50001000);
      expect(await lastBalanceAfter(from.id), await accountBalance(from.id));
      expect(await lastBalanceAfter(to.id), await accountBalance(to.id));
      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('账户初始余额修正后全量重算：末笔 == balance', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);

      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      expect(await balanceAfterOf(t1.id), 99999000);

      await (db.update(db.accounts)..where((t) => t.id.equals(account.id)))
          .write(AccountsCompanion(initialBalance: Value(200000000)));
      await recalcAccountBalances(db, account.id);

      expect(await accountBalance(account.id), 199999000);
      expect(await balanceAfterOf(t1.id), 199999000);
      expect(await lastBalanceAfter(account.id), await accountBalance(account.id));
      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('幂等：连续两次 recalcAccountBalances，第二次无任何变化', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'income',
        amount: 5000,
        datetime: DateTime(2026, 1, 2, 12),
      );

      await recalcAccountBalances(db, account.id);
      final first = await snapshotBalanceAfter();

      await recalcAccountBalances(db, account.id);
      final second = await snapshotBalanceAfter();

      expect(second, equals(first));
    });

    test('交叉验证：verifyRunningBalances 对正常数据集返回空', () async {
      await register();
      final a = await createAccount('A', initialBalance: 100000000);
      final b = await createAccount('B', initialBalance: 50000000);

      await transactions.add(
        journalId: journalId,
        accountId: a.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      await transactions.add(
        journalId: journalId,
        accountId: a.id,
        type: 'income',
        amount: 3000,
        datetime: DateTime(2026, 1, 2, 12),
      );
      await transactions.transfer(
        journalId: journalId,
        fromAccountId: a.id,
        toAccountId: b.id,
        amount: 2000,
        datetime: DateTime(2026, 1, 3, 12),
      );
      await transactions.add(
        journalId: journalId,
        accountId: b.id,
        type: 'expense',
        amount: 500,
        datetime: DateTime(2026, 1, 4, 12),
      );

      expect(await verifyRunningBalances(db), isEmpty);
    });

    test('迁移回填：balance_after 置 null 后 backfillRunningBalances 恢复不变式', () async {
      await register();
      final account = await createAccount('A', initialBalance: 100000000);
      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 1000,
        datetime: DateTime(2026, 1, 1, 12),
      );
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'income',
        amount: 5000,
        datetime: DateTime(2026, 1, 2, 12),
      );

      await (db.update(db.transactions)
            ..where((t) => t.accountId.equals(account.id)))
          .write(TransactionsCompanion(balanceAfter: Value(null)));

      expect((await txRow(t1.id)).balanceAfter, isNull);
      expect(await verifyRunningBalances(db), isNotEmpty, reason: '回填前不一致');

      await backfillRunningBalances(db);

      expect((await txRow(t1.id)).balanceAfter, isNotNull);
      expect(await verifyRunningBalances(db), isEmpty);
      expect(await lastBalanceAfter(account.id), await accountBalance(account.id));
    });
  });
}
