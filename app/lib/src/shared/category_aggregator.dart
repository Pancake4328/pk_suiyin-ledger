import 'package:drift/drift.dart'
    show ComparableExpr, ArithmeticAggregates, BooleanExpressionOperators;
import 'package:suiyin_ledger/src/data/database.dart';

/// 分类占比聚合工具（报表公共基础，M2.2 饼图使用）。
class CategoryAggregator {
  const CategoryAggregator._();

  /// 按 categoryId 分组求和某账本某类型在 [start, end] 的金额（单位：分）。
  /// 返回 {categoryId: 金额分}；categoryId 为 null 的流水（调整/转账等）忽略。
  static Future<Map<int, int>> sumByCategory(
    AppDatabase db, {
    required int journalId,
    required String type,
    required DateTime start,
    required DateTime end,
  }) async {
    // 三十七期 F4：SQL 侧 `SUM(amount) GROUP BY category_id`（空分类不返回行）。
    final cidExpr = db.transactions.categoryId;
    final sumExpr = db.transactions.amount.sum();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([cidExpr, sumExpr])
          ..where(db.transactions.journalId.equals(journalId) &
              db.transactions.type.equals(type) &
              db.transactions.datetime.isBiggerOrEqualValue(start) &
              db.transactions.datetime.isSmallerOrEqualValue(end) &
              db.transactions.categoryId.isNotNull())
          ..groupBy([cidExpr]))
        .get();
    final result = <int, int>{};
    for (final row in rows) {
      final categoryId = row.read(cidExpr);
      if (categoryId == null) continue;
      result[categoryId] = row.read(sumExpr) ?? 0;
    }
    return result;
  }

  /// 按分类求和并关联分类名；分类已删除时名称用「已删除分类」兜底。
  /// 按金额降序返回。
  static Future<List<({int categoryId, int amount, String name})>> sumWithNames(
    AppDatabase db, {
    required int journalId,
    required String type,
    required DateTime start,
    required DateTime end,
    String deletedName = '已删除分类',
  }) async {
    final sums = await sumByCategory(
      db,
      journalId: journalId,
      type: type,
      start: start,
      end: end,
    );
    final result = <({int categoryId, int amount, String name})>[];
    for (final entry in sums.entries) {
      final category = await (db.select(db.categories)
            ..where((t) => t.id.equals(entry.key)))
          .getSingleOrNull();
      result.add((
        categoryId: entry.key,
        amount: entry.value,
        name: category?.name ?? deletedName,
      ));
    }
    result.sort((a, b) => b.amount.compareTo(a.amount));
    return result;
  }
}