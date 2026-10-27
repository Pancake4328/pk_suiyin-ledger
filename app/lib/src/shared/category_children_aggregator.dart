import '../features/transactions/transactions_controller.dart' show TransactionBrief;

/// 三十六期 F6：一级分类下钻用的「二级分类（直接子分类）环比汇总」。
///
/// 口径与洞察页一致：
/// - 每个子分类的金额 = 该子分类**自身 + 全部后代**在该窗口内的流水；
/// - 直接记在一级分类上（不在任何子分类里）的流水单列为「未归入子分类」；
/// - 环比 = 本期 vs 紧邻的等长上一期。
class CategoryChildSummary {
  const CategoryChildSummary({
    required this.childId,
    required this.name,
    required this.current,
    required this.previous,
    required this.count,
  });

  /// 子分类 id；`null` 表示「直接记在一级分类上、未归入子分类」的部分。
  final int? childId;
  final String name;
  final int current;
  final int previous;

  /// 本期条数（用于"点开看流水"的对账）。
  final int count;

  /// 环比百分比（上一期为 0 时返回 null，界面显示「新增」）。
  double? get changeRatio {
    if (previous == 0) return current == 0 ? 0 : null;
    return (current - previous) / previous;
  }
}

class CategoryChildrenAggregator {
  CategoryChildrenAggregator._();

  /// [parentOf]：分类 id → 父分类 id；[names]：分类 id → 名称。
  static List<CategoryChildSummary> sumByChild({
    required List<TransactionBrief> txs,
    required int topCategoryId,
    required Map<int, int?> parentOf,
    required Map<int, String> names,
    required DateTime start,
    required DateTime end,
    required DateTime prevStart,
    required DateTime prevEnd,
    required String type,
  }) {
    // 直接子分类列表（保持稳定顺序：按 id 升序）
    final directChildren = <int>[
      for (final e in parentOf.entries)
        if (e.value == topCategoryId) e.key,
    ]..sort();

    // 子分类 → 自身+后代 集合
    final subtreeOf = <int, Set<int>>{
      for (final c in directChildren) c: _descendants([c], parentOf),
    };
    int sumIn(Set<int>? ids, DateTime s, DateTime e) {
      var total = 0;
      for (final t in txs) {
        if (t.type != type) continue;
        if (t.datetime.isBefore(s) || !t.datetime.isBefore(e)) continue;
        final cid = t.categoryId;
        if (ids == null) {
          if (cid != topCategoryId) continue;
        } else {
          if (cid == null || !ids.contains(cid)) continue;
        }
        total += t.amount;
      }
      return total;
    }

    int countIn(Set<int>? ids) {
      var n = 0;
      for (final t in txs) {
        if (t.type != type) continue;
        if (t.datetime.isBefore(start) || !t.datetime.isBefore(end)) continue;
        final cid = t.categoryId;
        if (ids == null) {
          if (cid != topCategoryId) continue;
        } else {
          if (cid == null || !ids.contains(cid)) continue;
        }
        n += 1;
      }
      return n;
    }

    final result = <CategoryChildSummary>[
      for (final c in directChildren)
        CategoryChildSummary(
          childId: c,
          name: names[c] ?? '未知分类',
          current: sumIn(subtreeOf[c], start, end),
          previous: sumIn(subtreeOf[c], prevStart, prevEnd),
          count: countIn(subtreeOf[c]),
        ),
    ];

    // 直接记在一级分类上、且不属于任何子分类的部分
    final directCurrent = sumIn(null, start, end);
    final directPrev = sumIn(null, prevStart, prevEnd);
    if (directCurrent != 0 || directPrev != 0) {
      result.add(CategoryChildSummary(
        childId: null,
        name: '未归入子分类',
        current: directCurrent,
        previous: directPrev,
        count: countIn(null),
      ));
    }
    return result;
  }

  static Set<int> _descendants(List<int> roots, Map<int, int?> parentOf) {
    final childrenOf = <int, List<int>>{};
    for (final e in parentOf.entries) {
      if (e.value == null) continue;
      childrenOf.putIfAbsent(e.value!, () => <int>[]).add(e.key);
    }
    final out = <int>{};
    final stack = <int>[...roots];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!out.add(id)) continue;
      final kids = childrenOf[id];
      if (kids != null) stack.addAll(kids);
    }
    return out;
  }
}
