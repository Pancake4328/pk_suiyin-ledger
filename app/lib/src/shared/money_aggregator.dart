import 'package:drift/drift.dart' show ComparableExpr;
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
    // 三十七期 F1：时间范围下推 SQL（原实现取全表再在 Dart 里过滤）。
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..where((t) => t.datetime.isBiggerOrEqualValue(start))
          ..where((t) => t.datetime.isSmallerOrEqualValue(end)))
        .get();
    var expense = 0;
    var income = 0;
    for (final row in rows) {
      if (row.type == 'expense') expense += row.amount;
      if (row.type == 'income') income += row.amount;
    }
    return {'expense': expense, 'income': income};
  }
}