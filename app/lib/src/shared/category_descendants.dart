/// 分类「祖先包含后代」展开工具（二十五期 F1）。
///
/// 预算消耗口径需要「某分类 + 其全部后代（子 / 孙 / …）」的集合；
/// 与分类统计的「向上归并到顶级祖先」不同，这里是 **向下展开**，语义不同，
/// 因此独立于此纯函数，不复用 [CategoryTopAggregator]。
library;

/// 求 [rootIds] 中每个分类自身及其全部后代（子 / 孙 / …）的 id 集合。
///
/// [parentOf] 为「分类 id → 父分类 id」映射；父为 `null` 表示顶级分类。
/// 找不到父记录的分类按顶级处理（其自身仍会被包含）。
///
/// [rootIds] 为空表示「不过滤 / 全部」，返回空集合；调用方据此区分整体预算。
/// 集合含重复输入时结果幂等。
///
/// 成环数据不会死循环（已访问节点自动跳过）。
Set<int> descendantCategoryIds(
  Iterable<int> rootIds,
  Map<int, int?> parentOf,
) {
  final childrenOf = <int, List<int>>{};
  for (final entry in parentOf.entries) {
    final parent = entry.value;
    if (parent == null) continue;
    childrenOf.putIfAbsent(parent, () => <int>[]).add(entry.key);
  }

  final result = <int>{};
  final stack = <int>[...rootIds];
  while (stack.isNotEmpty) {
    final id = stack.removeLast();
    if (!result.add(id)) continue; // 已访问：去重并防环
    final children = childrenOf[id];
    if (children != null) stack.addAll(children);
  }
  return result;
}
