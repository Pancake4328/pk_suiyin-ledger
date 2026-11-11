import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 四十期 F1：全局「数据已变更」广播。
///
/// 背景：三十七期把页面从"全量内存 state"改为"按需查库"后，
/// 各页面/Provider 会缓存查询结果（账单月列表、`fullHistoryTransactionsProvider`、
/// 统计页快照、洞察页 `reportCache` 等）。此前数据变更后只刷新 controllers，
/// 这些缓存不会失效 → 记账/编辑/周期生成/导入后页面显示旧数据。
///
/// 约定：**所有成功写库的路径**完成后 `bump()` 一次；需要最新数据的页面/Provider
/// `watch`/`listen` 本 Provider 并重查。失败路径不得 bump。
class DataRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final dataRevisionProvider =
    NotifierProvider<DataRevision, int>(DataRevision.new);

/// 便捷入口：在任意 `WidgetRef`/`Ref` 上广播一次数据变更。
extension DataRevisionRef on WidgetRef {
  void bumpDataRevision() => read(dataRevisionProvider.notifier).bump();
}
