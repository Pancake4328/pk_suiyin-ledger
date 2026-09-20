/// 逐笔余额计算（纯函数，无副作用）。
///
/// 差额语义与 balance_calculator.dart 的 recalcAccountBalance 完全一致：
///   expense / transfer_out  → 减 amount
///   income / transfer_in / adjust → 加 amount（adjust 的 amount 可为负）
///   其它类型 → 0（未知类型不影响余额）
///
/// 计算方式：以「该账户最新一笔流水发生后的余额 == 账户当前余额」为锚点，
/// 由新到旧逐笔回推，得到每一笔发生后的账户余额。
library;

/// 流水行所需的最小字段（与 drift 解耦，便于单测）。
class BalanceRow {
  const BalanceRow({
    required this.id,
    required this.datetime,
    required this.type,
    required this.amount,
  });

  final int id;
  final DateTime datetime;
  final String type;
  final int amount;
}

/// 单笔流水对账户余额的影响（分）。与 balance_calculator.dart 口径保持一致。
int balanceDeltaOf(String type, int amount) {
  switch (type) {
    case 'expense':
    case 'transfer_out':
      return -amount;
    case 'income':
    case 'transfer_in':
    case 'adjust':
      return amount;
    default:
      return 0;
  }
}

/// 返回「每一笔流水发生后该账户的余额（分）」，键为流水 id。
///
/// [rows] 必须是**同一个账户**的全部流水（顺序不限）；
/// [currentBalance] 是该账户当前余额（= initialBalance + Σ差额），
/// 因此最新一笔的返回值恒等于 [currentBalance]。
/// 排序：时间新 → 旧；时间相同按 id 倒序，保证结果稳定。
Map<int, int> runningBalancesAfter(
  Iterable<BalanceRow> rows, {
  required int currentBalance,
}) {
  final list = rows.toList()
    ..sort((a, b) {
      final byTime = b.datetime.compareTo(a.datetime);
      return byTime != 0 ? byTime : b.id.compareTo(a.id);
    });

  final result = <int, int>{};
  var balance = currentBalance;
  for (final row in list) {
    result[row.id] = balance; // 该笔发生后的余额
    balance -= balanceDeltaOf(row.type, row.amount); // 回推到该笔之前
  }
  return result;
}

/// 多账户版本：把「按账户分组的流水」+「各账户当前余额」汇总为
/// 一张「流水 id → 该笔发生后余额（分）」的总表。
///
/// [rowsByAccount] 的键是账户 id，值是该账户的**全部**流水（顺序不限）；
/// [currentBalanceByAccount] 是账户 id → 当前余额（分）。
/// 缺失当前余额的账户会被跳过（其流水在结果中无对应项）。
Map<int, int> runningBalancesForAccounts({
  required Map<int, List<BalanceRow>> rowsByAccount,
  required Map<int, int> currentBalanceByAccount,
}) {
  final result = <int, int>{};
  for (final entry in rowsByAccount.entries) {
    final balance = currentBalanceByAccount[entry.key];
    if (balance == null || entry.value.isEmpty) continue;
    result.addAll(
      runningBalancesAfter(entry.value, currentBalance: balance),
    );
  }
  return result;
}
