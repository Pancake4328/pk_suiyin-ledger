import 'package:drift/drift.dart';

import 'database.dart';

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
Future<int> recalcAccountBalance(AppDatabase db, int accountId) async {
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