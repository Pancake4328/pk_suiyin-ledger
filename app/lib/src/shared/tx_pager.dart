import '../features/transactions/transactions_controller.dart'
    show TransactionBrief;
import 'tx_query_service.dart';

import '../data/database.dart';

/// 三十七期 F3：流水分页加载器（**keyset 游标**，避免 OFFSET 深翻页退化）。
///
/// 用法：页面持有一个 [TxPager]，`reset()` 拉第一页；滚动到底时 `loadMore()`。
/// 游标取"上一页最后一行"的 `(datetime, id)`，因此新增流水不会导致重复/漏行
/// （新增只会出现在下一次 reset）。
class TxPager {
  TxPager({
    required this.load,
    this.pageSize = 200,
  });

  /// 加载一页：`before*` 为游标（首页为 null）。
  final Future<List<TransactionBrief>> Function(
    DateTime? beforeDatetime,
    int? beforeId,
    int limit,
  ) load;

  final int pageSize;

  final List<TransactionBrief> rows = [];
  bool loading = false;
  bool hasMore = true;
  bool _disposed = false;

  void dispose() => _disposed = true;

  /// 拉第一页（下拉刷新/条件变化时调用）。
  Future<void> reset() async {
    if (loading) return;
    loading = true;
    try {
      final page = await load(null, null, pageSize);
      if (_disposed) return;
      rows
        ..clear()
        ..addAll(page);
      hasMore = page.length >= pageSize;
    } finally {
      loading = false;
    }
  }

  /// 追加下一页。
  Future<void> loadMore() async {
    if (loading || !hasMore || rows.isEmpty) return;
    loading = true;
    try {
      final last = rows.last;
      final page = await load(last.datetime, last.id, pageSize);
      if (_disposed) return;
      // keyset 保证不重复；这里再兜一层去重防数据竞态
      final existing = {for (final r in rows) r.id};
      rows.addAll(page.where((r) => !existing.contains(r.id)));
      hasMore = page.length >= pageSize;
    } finally {
      loading = false;
    }
  }
}

/// 便捷构造：按通用条件分页查询。
TxPager pagerForQuery(
  AppDatabase db, {
  required int journalId,
  DateTime? start,
  DateTime? end,
  bool endInclusive = false,
  Set<int>? categoryIds,
  int? accountId,
  String? type,
  bool onlyUncategorized = false,
  Set<int>? knownCategoryIds,
  int pageSize = 200,
}) =>
    TxPager(
      pageSize: pageSize,
      load: (beforeDatetime, beforeId, limit) => TxQueryService.query(
        db,
        journalId: journalId,
        start: start,
        end: end,
        endInclusive: endInclusive,
        categoryIds: categoryIds,
        accountId: accountId,
        type: type,
        onlyUncategorized: onlyUncategorized,
        knownCategoryIds: knownCategoryIds,
        cursorDatetime: beforeDatetime,
        cursorId: beforeId,
        limit: limit,
      ),
    );
