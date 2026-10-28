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
    // 三十八期 F1：一次读取同时算出「账户总差额」与「逐笔余额」，
    // 避免原来"先全量读一遍算余额、再全量读一遍算逐笔"的两次扫描。
    final result = await _computeAndWriteRunningBalances(
      db,
      accountId,
      fromTransactionId: fromTransactionId,
    );
    final account = await (db.select(db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingleOrNull();
    if (account == null) {
      throw StateError('账户不存在: $accountId');
    }
    final balance = account.initialBalance + result.totalDiff;
    if (account.balance != balance) {
      await (db.update(db.accounts)..where((t) => t.id.equals(accountId)))
          .write(AccountsCompanion(balance: Value(balance)));
    }
    return balance;
  });
}

/// 重算某账户的「逐笔余额」并写入 transactions.balance_after（二十期）。
///
/// 三十八期 F1：写回方式改为**分批 CASE UPDATE**（一次几百行），不再是逐条 UPDATE；
/// 口径不变，写入仍只在"与期望值不同"时发生。
///
/// [fromTransactionId] 为 null → 全量重算；给定 → 从该笔起往后增量重算
/// （以「该笔**前一笔**的 balance_after」为起点；前一笔无值则自动退化为全量）。
/// 差额规则复用 running_balance.dart 的 balanceDeltaOf，保证与账户余额口径一致。
Future<void> recomputeRunningBalances(
  AppDatabase db,
  int accountId, {
  int? fromTransactionId,
}) async {
  await _computeAndWriteRunningBalances(
    db,
    accountId,
    fromTransactionId: fromTransactionId,
  );
}

/// 一次扫描完成「逐笔余额计算 + 分批写回」，同时返回**账户总差额**。
///
/// 三十八期 F1：
/// - 只取所需列（id/type/amount/datetime/balance_after），不再materialize整行；
/// - 写回按 [_balanceUpdateBatch] 行/批用 CASE UPDATE；
/// - 顺带返回 totalDiff，供 [recalcAccountBalances] 一次写账户余额（省掉第二次全表读）。
Future<({int totalDiff, int lastBalance})> _computeAndWriteRunningBalances(
  AppDatabase db,
  int accountId, {
  int? fromTransactionId,
}) async {
  final account = await (db.select(db.accounts)
        ..where((a) => a.id.equals(accountId)))
      .getSingleOrNull();
  if (account == null) {
    throw StateError('账户不存在: $accountId');
  }

  final idCol = db.transactions.id;
  final typeCol = db.transactions.type;
  final amountCol = db.transactions.amount;
  final dtCol = db.transactions.datetime;
  final afterCol = db.transactions.balanceAfter;
  final rows = await (db.selectOnly(db.transactions)
        ..addColumns([idCol, typeCol, amountCol, dtCol, afterCol])
        ..where(db.transactions.accountId.equals(accountId))
        ..orderBy([
          OrderingTerm.asc(dtCol),
          OrderingTerm.asc(idCol),
        ]))
      .get();

  // 一次性算总差额（全量口径，用于账户余额）。
  var totalDiff = 0;
  final ids = <int>[];
  final types = <String>[];
  final amounts = <int>[];
  final afters = <int?>[];
  for (final row in rows) {
    final id = row.read(idCol)!;
    final type = row.read(typeCol)!;
    final amount = row.read(amountCol)!;
    ids.add(id);
    types.add(type);
    amounts.add(amount);
    afters.add(row.read(afterCol));
    totalDiff += balanceDeltaOf(type, amount);
  }

  var start = 0;
  var running = account.initialBalance;
  if (fromTransactionId != null) {
    final idx = ids.indexOf(fromTransactionId);
    if (idx < 0) {
      // 该笔已不存在（例如刚被删除）：退化为全量
      start = 0;
      running = account.initialBalance;
    } else if (idx == 0) {
      start = 0;
      running = account.initialBalance;
    } else {
      final prevAfter = afters[idx - 1];
      if (prevAfter == null) {
        start = 0;
        running = account.initialBalance;
      } else {
        start = idx;
        running = prevAfter;
      }
    }
  }

  final changedIds = <int>[];
  final changedValues = <int>[];
  for (var i = start; i < ids.length; i++) {
    running += balanceDeltaOf(types[i], amounts[i]);
    if (afters[i] != running) {
      changedIds.add(ids[i]);
      changedValues.add(running);
    }
  }
  await _batchUpdateRunningBalances(db, changedIds, changedValues);
  return (totalDiff: totalDiff, lastBalance: running);
}

/// 每批 UPDATE 的行数（受 SQLite 变量数限制：3 参数/行 → 500 行 = 1500 参数）。
const int _balanceUpdateBatch = 500;

/// 用 `UPDATE ... SET balance_after = CASE id WHEN ... END WHERE id IN (...)` 批量写回。
Future<void> _batchUpdateRunningBalances(
  AppDatabase db,
  List<int> ids,
  List<int> values,
) async {
  for (var start = 0; start < ids.length; start += _balanceUpdateBatch) {
    final end = (start + _balanceUpdateBatch) > ids.length
        ? ids.length
        : start + _balanceUpdateBatch;
    final n = end - start;
    final caseSql = StringBuffer('CASE id');
    final args = <Object?>[];
    for (var i = start; i < end; i++) {
      caseSql.write(' WHEN ? THEN ?');
      args
        ..add(ids[i])
        ..add(values[i]);
    }
    caseSql.write(' END');
    final placeholders = List<String>.filled(n, '?').join(',');
    for (var i = start; i < end; i++) {
      args.add(ids[i]);
    }
    await db.customStatement(
      'UPDATE transactions SET balance_after = $caseSql '
      'WHERE id IN ($placeholders)',
      args,
    );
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