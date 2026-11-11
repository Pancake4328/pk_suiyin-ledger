import 'package:drift/drift.dart' show ComparableExpr, OrderingTerm, BooleanExpressionOperators;

import '../data/database.dart';
import '../features/transactions/transactions_controller.dart'
    show TransactionBrief;

/// 三十七期 F2：流水按条件查询（**从数据库按需取**，不再拿全量内存 state 过滤）。
///
/// 口径与 `TransactionsController.load()` 一致：`datetime DESC, id DESC`。
/// 所有条件下推 SQL（索引见 F1），`limit` 用于分页/首屏按需加载。
class TxQueryService {
  const TxQueryService._();

  /// 通用查询。
  ///
  /// - [start] / [end]：半开区间 `[start, end)`；为 null 表示不限；
  /// - [categoryIds]：分类集合（调用方负责展开后代）；空集合 = 不命中任何行；
  /// - [accountId] / [type] / [onlyUncategorized]：可选过滤；
  /// - [limit]：最多返回行数（分页）。
  static Future<List<TransactionBrief>> query(
    AppDatabase db, {
    required int journalId,
    DateTime? start,
    DateTime? end,
    Set<int>? categoryIds,
    int? accountId,
    String? type,
    /// 只看未分类（`categoryId == null`，或 categoryId 不在 [knownCategoryIds] 中 = 分类已删除）。
    bool onlyUncategorized = false,

    /// 当前账本**现存**分类 id 集合（用于判定"已删除分类"）；为空表示不做删除判定。
    Set<int>? knownCategoryIds,
    /// 结束时间是否**含端点**（默认半开区间 `[start, end)`）。
    bool endInclusive = false,
    /// keyset 游标：只取**严格早于** `(cursorDatetime, cursorId)` 的行（用于"加载更多"）。
    DateTime? cursorDatetime,
    int? cursorId,
    int? limit,
  }) async {
    final q = db.select(db.transactions)
      ..where((t) => t.journalId.equals(journalId));
    if (start != null) {
      q.where((t) => t.datetime.isBiggerOrEqualValue(start));
    }
    if (end != null) {
      final bound =
          endInclusive ? end.add(const Duration(microseconds: 1)) : end;
      q.where((t) => t.datetime.isSmallerThanValue(bound));
    }
    if (accountId != null) {
      q.where((t) => t.accountId.equals(accountId));
    }
    if (type != null) {
      q.where((t) => t.type.equals(type));
    }
    if (onlyUncategorized) {
      // 四十期 F4：与统计页「未分类」口径一致 —— null 分类 **或** 分类已被删除。
      if (knownCategoryIds == null) {
        q.where((t) => t.categoryId.isNull());
      } else {
        q.where((t) =>
            t.categoryId.isNull() |
            (t.categoryId.isNotNull() & t.categoryId.isNotIn(knownCategoryIds)));
      }
    }
    if (cursorDatetime != null) {
      final cid = cursorId ?? 0;
      q.where((t) =>
          t.datetime.isSmallerThanValue(cursorDatetime) |
          (t.datetime.equals(cursorDatetime) & t.id.isSmallerThanValue(cid)));
    }
    q.orderBy([
      (t) => OrderingTerm.desc(t.datetime),
      (t) => OrderingTerm.desc(t.id),
    ]);
    if (limit != null) {
      q.limit(limit);
    }
    final rows = await q.get();
    // 分类集合通常是「自身 + 后代」展开，元素多时用 IN 未必更快；
    // 这里在时间窗（已下推）结果上过滤，行数受窗口约束。
    final filtered = categoryIds == null
        ? rows
        : [
            for (final r in rows)
              if (r.categoryId != null && categoryIds.contains(r.categoryId)) r,
          ];
    return [for (final r in filtered) TransactionBrief.fromTransaction(r)];
  }

  /// 按 id 取单条流水（详情页/编辑刷新用，不依赖内存 state）。
  static Future<TransactionBrief?> byId(AppDatabase db, int id) async {
    final row = await (db.select(db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : TransactionBrief.fromTransaction(row);
  }

  /// 某月流水（半开区间）。
  static Future<List<TransactionBrief>> byMonth(
    AppDatabase db, {
    required int journalId,
    required DateTime month,
    int? limit,
  }) =>
      query(
        db,
        journalId: journalId,
        start: DateTime(month.year, month.month),
        end: DateTime(month.year, month.month + 1),
        limit: limit,
      );

  /// 最近 [limit] 条（跨月）。
  static Future<List<TransactionBrief>> latest(
    AppDatabase db, {
    required int journalId,
    required int limit,
  }) =>
      query(db, journalId: journalId, limit: limit);

  /// 最近一条流水的时间（用于"跳最近有数据月"等轻量判断）；无数据返回 null。
  static Future<DateTime?> latestDatetime(
    AppDatabase db, {
    required int journalId,
  }) async {
    final q = db.select(db.transactions)
      ..where((t) => t.journalId.equals(journalId))
      ..orderBy([(t) => OrderingTerm.desc(t.datetime)])
      ..limit(1);
    final rows = await q.get();
    return rows.isEmpty ? null : rows.first.datetime;
  }
}
