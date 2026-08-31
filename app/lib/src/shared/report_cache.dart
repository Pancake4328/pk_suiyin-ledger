/// 报表聚合结果内存缓存（键 = 类型+账本+月份），流水变化时整体失效。
final reportCache = <String, dynamic>{};

/// 报表聚合缓存键：kind 区分聚合类型与粒度（日/周/月/年用不同前缀避免串缓存），
/// month 为 null 时用 0 表示该聚合无月份维度。
String reportCacheKey(String kind, int journalId, {int? month, int year = 0}) =>
    '$kind-$journalId-$year-${month ?? 0}';

/// 先查缓存，命中直接返回缓存值；未命中执行 compute 并在返回后写缓存。
Future<T> cachedReportAggregate<T>(
  String key,
  Future<T> Function() compute,
) async {
  final hit = reportCache[key];
  if (hit != null) return hit as T;
  final value = await compute();
  reportCache[key] = value;
  return value;
}