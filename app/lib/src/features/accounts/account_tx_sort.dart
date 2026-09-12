import '../transactions/transactions_controller.dart';

/// 本账户流水排序（十期 Q4）：
/// 时间倒序；**同一时刻按 id 倒序**——与 transactionsController 的查询排序保持一致，
/// 避免"同日同时刻"记录展示顺序随机（原实现只按 datetime 单键排序，顺序不稳定）。
List<TransactionBrief> sortAccountTransactions(List<TransactionBrief> txs) {
  final list = List<TransactionBrief>.of(txs);
  list.sort((a, b) {
    final byTime = b.datetime.compareTo(a.datetime);
    return byTime != 0 ? byTime : b.id.compareTo(a.id);
  });
  return list;
}
