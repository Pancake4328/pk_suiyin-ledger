import 'package:suiyin_ledger/src/data/database.dart';

import 'category_aggregator.dart';
import 'money_aggregator.dart';

/// 一级分类统计项（十一期 R4）：一级分类（parentId == null）在区间内的金额合计，
/// 金额 = 该一级分类自身 + 其全部后代（子 / 孙 / …，一律向上归入顶级祖先）。
/// 金额为 0 的一级分类不返回。
class CategoryTopSummary {
  const CategoryTopSummary({
    required this.topCategoryId,
    required this.name,
    required this.icon,
    required this.amount,
    required this.categoryIds,
  });

  final int topCategoryId;
  final String name;
  final String icon;
  final int amount;

  /// 该一级分类自身 + 全部后代（子 / 孙 / …）id（供流水钻取过滤）。
  final Set<int> categoryIds;
}

/// 一级分类归并聚合（报表用）。
class CategoryTopAggregator {
  const CategoryTopAggregator._();

  /// 「未分类」合成条目的 id 哨兵（真实分类 id 恒为正数）。
  static const int uncategorizedId = -1;

  /// 按一级分类归并 [type] 在 [start, end] 的金额。
  ///
  /// [includeUncategorized] 为 true 时，额外把**无分类归属**的流水
  /// （categoryId 为空、指向已删除分类、或父链断裂/成环）合并为一条
  /// 名称为 [uncategorizedName] 的「未分类」条目（id = [uncategorizedId]），
  /// 金额 = 区间内该类型全部流水合计 − 已归并的一级分类合计，保证不静默丢弃。
  /// 默认为 false，保持「一级分类统计」既有口径不变。
  static Future<List<CategoryTopSummary>> sumByTopCategory(
    AppDatabase db, {
    required int journalId,
    required String type,
    required DateTime start,
    required DateTime end,
    bool includeUncategorized = false,
    String uncategorizedName = '未分类',
  }) async {
    final cats = await (db.select(db.categories)
          ..where((c) => c.journalId.equals(journalId)))
        .get();
    final sums = await CategoryAggregator.sumByCategory(
      db,
      journalId: journalId,
      type: type,
      start: start,
      end: end,
    );

    // 一级分类（parentId == null）元信息
    final metaByTop = <int, ({String name, String icon})>{};
    final parentOf = <int, int?>{};
    for (final c in cats) {
      parentOf[c.id] = c.parentId;
      if (c.parentId == null) {
        metaByTop[c.id] = (name: c.name, icon: c.icon);
      }
    }

    // 一级分类 → 自身 + 全部后代 id 集合：任意层级一律向上找到顶级祖先。
    final idsByTop = <int, Set<int>>{};
    for (final c in cats) {
      final topId = _topAncestorId(c.id, parentOf);
      if (topId == null || !metaByTop.containsKey(topId)) continue; // 孤儿/环跳过
      idsByTop.putIfAbsent(topId, () => <int>{}).add(c.id);
    }

    final result = <CategoryTopSummary>[];
    for (final entry in metaByTop.entries) {
      final ids = idsByTop[entry.key] ?? <int>{entry.key};
      var sum = 0;
      for (final id in ids) {
        sum += sums[id] ?? 0;
      }
      if (sum == 0) continue; // 金额为 0 的一级分类不显示
      result.add(CategoryTopSummary(
        topCategoryId: entry.key,
        name: entry.value.name,
        icon: entry.value.icon,
        amount: sum,
        categoryIds: ids,
      ));
    }

    if (includeUncategorized) {
      final byType = await MoneyAggregator.sumByType(
        db,
        journalId: journalId,
        start: start,
        end: end,
      );
      final attributed = result.fold<int>(0, (s, e) => s + e.amount);
      final rest = (byType[type] ?? 0) - attributed;
      if (rest > 0) {
        result.add(CategoryTopSummary(
          topCategoryId: uncategorizedId,
          name: uncategorizedName,
          icon: '',
          amount: rest,
          categoryIds: const <int>{},
        ));
      }
    }

    result.sort((a, b) => b.amount.compareTo(a.amount));
    return result;
  }

  /// 沿父链向上找到顶级祖先 id（parentId == null 者）；孤儿（父缺失）或成环返回 null。
  static int? _topAncestorId(int startId, Map<int, int?> parentOf) {
    final seen = <int>{};
    var current = startId;
    while (true) {
      if (!seen.add(current)) return null; // 成环
      final parent = parentOf[current];
      if (parent == null) return current; // 已到顶级
      if (!parentOf.containsKey(parent)) return null; // 父分类已删除（孤儿）
      current = parent;
    }
  }
}
