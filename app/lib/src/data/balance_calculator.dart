import 'package:drift/drift.dart';

import 'database.dart';
import 'running_balance.dart';

/// 账户余额 = initialBalance + Σ(该账户全部流水差额)。
/// 流水差额规则：
///   - `expense`     → 减 amount（支出）
///   - `income`      → 加 amount（收入）
///   - `transfer_out`→ 减 amount（转出账户记录）
///   - `transfer_in` → 加 amount（转入账户记录）
///   - `adjust`      → 加 amount（amount 可为负，负值即调减）
///   - 其他未匹配类型 → 按 0 处理（未知类型在 M1.8 落地前不做余额影响）
/// 转账约定：一笔转账产生两条 type='transfer' 的流水，转出账户那条记
/// `type='transfer_out'`，转入账户那条记 `type='transfer_in'`（M1.9 按此实现；
/// 若 M1.9 改为其他约定，需同步本函数）。
Future<int> _recomputeAccountBalance(AppDatabase db, int accountId) async {
  final rows = await (db.select(db.transactions)
        ..where((t) => t.accountId.equals(accountId)))
      .get();

  var diff = 0;
  for (final tx in rows) {
    switch (tx.type) {
      case 'expense':
      case 'transfer_out':
        diff -= tx.amount;
      case 'income':
      case 'transfer_in':
      case 'adjust':
        diff += tx.amount;
      default:
        break; // 未匹配类型按 0 处理
    }
  }

  final account = await (db.select(db.accounts)
        ..where((t) => t.id.equals(accountId)))
      .getSingleOrNull();
  if (account == null) {
    throw StateError('账户不存在: $accountId');
  }
  final balance = account.initialBalance + diff;
  await db.transaction(() async {
    await (db.update(db.accounts)..where((t) => t.id.equals(accountId)))
        .write(AccountsCompanion(balance: Value(balance)));
  });
  return balance;
}

/// **唯一的余额维护入口（二十期）**：在同一事务内
/// ① 重算账户余额（Accounts.balance）② 重算该账户的逐笔余额（Transactions.balance_after）。
///
/// [fromTransactionId] 仅作为逐笔重算的增量起点（可选优化）；
/// 无论是否给出，写入都只在「与期望值不同」时发生，因此开销与受影响行数成正比。
Future<int> recalcAccountBalances(
  AppDatabase db,
  int accountId, {
  int? fromTransactionId,
}) async {
  return db.transaction(() async {
    final balance = await _recomputeAccountBalance(db, accountId);
    await recomputeRunningBalances(
      db,
      accountId,
      fromTransactionId: fromTransactionId,
    );
    return balance;
  });
}

/// 重算某账户的「逐笔余额」并写入 transactions.balance_after（二十期）。
///
/// [fromTransactionId] 为 null → 全量重算；给定 → 从该笔起往后增量重算
/// （以「该笔**前一笔**的 balance_after」为起点；前一笔无值则自动退化为全量）。
/// 差额规则复用 running_balance.dart 的 balanceDeltaOf，保证与账户余额口径一致。
Future<void> recomputeRunningBalances(
  AppDatabase db,
  int accountId, {
  int? fromTransactionId,
}) async {
  final account = await (db.select(db.accounts)
        ..where((t) => t.id.equals(accountId)))
      .getSingleOrNull();
  if (account == null) {
    throw StateError('账户不存在: $accountId');
  }

  final txs = await (db.select(db.transactions)
        ..where((t) => t.accountId.equals(accountId)))
      .get();
  txs.sort((a, b) {
    final byTime = a.datetime.compareTo(b.datetime);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });

  var start = 0;
  var running = account.initialBalance;
  if (fromTransactionId != null) {
    final idx = txs.indexWhere((t) => t.id == fromTransactionId);
    if (idx < 0) return; // 该笔已不存在（例如刚被删除）：由调用方传后继笔或无参调用
    final prev = idx > 0 ? txs[idx - 1] : null;
    final prevAfter = prev?.balanceAfter;
    if (idx == 0) {
      start = 0;
      running = account.initialBalance;
    } else if (prevAfter == null) {
      start = 0; // 前一笔缺值 → 退化为全量
      running = account.initialBalance;
    } else {
      start = idx;
      running = prevAfter;
    }
  }

  for (var i = start; i < txs.length; i++) {
    final t = txs[i];
    running += balanceDeltaOf(t.type, t.amount);
    if (t.balanceAfter != running) {
      await (db.update(db.transactions)..where((x) => x.id.equals(t.id)))
          .write(TransactionsCompanion(balanceAfter: Value(running)));
    }
  }
}

/// 迁移回填：对所有存在 balance_after 为 NULL 流水的账户做一次全量重算。
Future<void> backfillRunningBalances(AppDatabase db) async {
  final rows = await (db.selectOnly(db.transactions)
        ..addColumns([db.transactions.accountId])
        ..where(db.transactions.balanceAfter.isNull())
        ..groupBy([db.transactions.accountId]))
      .get();
  for (final row in rows) {
    final id = row.read(db.transactions.accountId);
    if (id != null) {
      await recomputeRunningBalances(db, id);
    }
  }
}

/// 校验不变式：I1（逐笔递推）/ I2（末笔 == 账户余额）。
/// 返回不一致描述列表，空列表 = 全部一致。（I3 由 balanceDeltaOf 与账户余额重算共同保证）
Future<List<String>> verifyRunningBalances(AppDatabase db) async {
  final problems = <String>[];
  final accounts = await db.select(db.accounts).get();
  for (final a in accounts) {
    final txs = await (db.select(db.transactions)
          ..where((t) => t.accountId.equals(a.id)))
        .get();
    txs.sort((x, y) {
      final byTime = x.datetime.compareTo(y.datetime);
      return byTime != 0 ? byTime : x.id.compareTo(y.id);
    });

    var running = a.initialBalance;
    for (final t in txs) {
      running += balanceDeltaOf(t.type, t.amount);
      if (t.balanceAfter != running) {
        problems.add(
            '账户#${a.id}(${a.name}) 流水#${t.id}: 期望 $running 实际 ${t.balanceAfter}');
      }
    }
    if (txs.isEmpty) {
      if (a.balance != a.initialBalance) {
        problems.add('账户#${a.id}(${a.name}) 无流水但余额 ${a.balance} ≠ 初始 ${a.initialBalance}');
      }
    } else if (txs.last.balanceAfter != a.balance) {
      problems.add(
          '账户#${a.id}(${a.name}) 末笔余额 ${txs.last.balanceAfter} ≠ 账户余额 ${a.balance}');
    }
  }
  return problems;
}