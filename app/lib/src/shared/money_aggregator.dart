import 'package:drift/drift.dart'
    show ComparableExpr, ArithmeticAggregates, BooleanExpressionOperators;
import 'package:suiyin_ledger/src/data/database.dart';

/// 流水金额聚合工具（报表公共基础，M2.2-M2.6 复用）。
class MoneyAggregator {
  const MoneyAggregator._();

  /// 统计某账本 datetime ∈ [start, end] 的支出/收入总额（单位：分）。
  /// 返回 {expense: 支出分, income: 收入分}。
  static Future<Map<String, int>> sumByType(
    AppDatabase db, {
    required int journalId,
    required DateTime start,
    required DateTime end,
  }) async {
    // 三十七期 F4：SQL 侧 `SUM(amount) GROUP BY type`（不再把区间行读进 Dart）。
    final typeExpr = db.transactions.type;
    final sumExpr = db.transactions.amount.sum();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([typeExpr, sumExpr])
          ..where(db.transactions.journalId.equals(journalId) &
              db.transactions.datetime.isBiggerOrEqualValue(start) &
              db.transactions.datetime.isSmallerOrEqualValue(end))
          ..groupBy([typeExpr]))
        .get();
    var expense = 0;
    var income = 0;
    for (final row in rows) {
      final type = row.read(typeExpr);
      final sum = row.read(sumExpr) ?? 0;
      if (type == 'expense') expense = sum;
      if (type == 'income') income = sum;
    }
    return {'expense': expense, 'income': income};
  }
}