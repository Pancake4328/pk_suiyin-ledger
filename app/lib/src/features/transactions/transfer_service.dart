import 'package:drift/drift.dart';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';

class TransferGroup {
  const TransferGroup({
    required this.pairId,
    required this.fromAccountId,
    required this.fromName,
    required this.toAccountId,
    required this.toName,
    required this.amount,
    required this.datetime,
    required this.note,
  });

  final int pairId;
  final int fromAccountId;
  final String fromName;
  final int toAccountId;
  final String toName;
  final int amount;
  final DateTime datetime;
  final String note;
}

class TransferService {
  TransferService(this.db);

  final AppDatabase db;

  static const int _maxAmount = 999999999;

  /// 一笔转账写两条成对流水：transfer_out（转出减）/ transfer_in（转入加）共享同一 pairId。
  /// pairId 用时间戳生成（microsecondsSinceEpoch，足够唯一且无需查询）。
  Future<int> transfer({
    required int fromAccountId,
    required int toAccountId,
    required int amount,
    DateTime? datetime,
    String note = '',
  }) async {
    if (amount <= 0) {
      throw StateError('转账金额必须大于0');
    }
    if (amount > _maxAmount) {
      throw StateError('金额过大');
    }
    if (fromAccountId == toAccountId) {
      throw StateError('不能转账到同一账户');
    }
    final fromAccount = await (db.select(db.accounts)
          ..where((t) => t.id.equals(fromAccountId)))
        .getSingleOrNull();
    if (fromAccount == null) {
      throw StateError('账户不存在');
    }
    final toAccount = await (db.select(db.accounts)
          ..where((t) => t.id.equals(toAccountId)))
        .getSingleOrNull();
    if (toAccount == null) {
      throw StateError('账户不存在');
    }
    if (fromAccount.balance < amount) {
      throw StateError('转出账户余额不足');
    }

    final pairId = DateTime.now().microsecondsSinceEpoch;
    final txDatetime = datetime ?? DateTime.now();
    await db.transaction(() async {
      final now = DateTime.now();
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: fromAccount.journalId,
            accountId: fromAccountId,
            type: 'transfer_out',
            amount: amount,
            categoryId: const Value(null),
            datetime: txDatetime,
            note: Value(note),
            transferPairId: Value(pairId),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ));
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: fromAccount.journalId,
            accountId: toAccountId,
            type: 'transfer_in',
            amount: amount,
            categoryId: const Value(null),
            datetime: txDatetime,
            note: Value(note),
            transferPairId: Value(pairId),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ));
      await recalcAccountBalances(db, fromAccountId);
      await recalcAccountBalances(db, toAccountId);
    });
    return pairId;
  }

  Future<void> deleteTransfer(int pairId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) => t.transferPairId.equals(pairId)))
        .get();
    await db.transaction(() async {
      await (db.delete(db.transactions)
            ..where((t) => t.transferPairId.equals(pairId)))
          .go();
      final accountIds = <int>{};
      for (final row in rows) {
        accountIds.add(row.accountId);
      }
      for (final accountId in accountIds) {
        await recalcAccountBalances(db, accountId);
      }
    });
  }

  Future<List<TransferGroup>> listTransfers({int? journalId}) async {
    final query = db.select(db.transactions)
      ..where((t) => t.transferPairId.isNotNull());
    if (journalId != null) {
      query.where((t) => t.journalId.equals(journalId));
    }
    final rows = await query.get();
    final accounts = await db.select(db.accounts).get();
    final nameById = {for (final account in accounts) account.id: account.name};

    final byPair = <int, List<Transaction>>{};
    for (final row in rows) {
      byPair.putIfAbsent(row.transferPairId!, () => []).add(row);
    }

    final groups = <TransferGroup>[];
    for (final entry in byPair.entries) {
      Transaction? outTx;
      Transaction? inTx;
      for (final row in entry.value) {
        if (row.type == 'transfer_out') {
          outTx = row;
        } else if (row.type == 'transfer_in') {
          inTx = row;
        }
      }
      if (outTx == null || inTx == null) {
        continue;
      }
      groups.add(TransferGroup(
        pairId: entry.key,
        fromAccountId: outTx.accountId,
        fromName: nameById[outTx.accountId] ?? '',
        toAccountId: inTx.accountId,
        toName: nameById[inTx.accountId] ?? '',
        amount: outTx.amount,
        datetime: outTx.datetime,
        note: outTx.note,
      ));
    }
    groups.sort((a, b) => b.datetime.compareTo(a.datetime));
    return groups;
  }
}