import 'package:bookkeeping_app/src/data/database.dart';

import 'category_aggregator.dart';

/// 一级分类统计项（十一期 R4）：一级分类（parentId == null）在区间内的金额合计，
/// 金额 = 该一级分类自身 + 其全部子分类。金额为 0 的一级分类不返回。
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

  /// 该一级分类自身 + 全部子分类 id（供流水钻取过滤）。
  final Set<int> categoryIds;
}

/// 一级分类归并聚合（报表用）。
class CategoryTopAggregator {
  const CategoryTopAggregator._();

  static Future<List<CategoryTopSummary>> sumByTopCategory(
    AppDatabase db, {
    required int journalId,
    required String type,
    required DateTime start,
    required DateTime end,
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
    for (final c in cats) {
      if (c.parentId == null) {
        metaByTop[c.id] = (name: c.name, icon: c.icon);
      }
    }

    // 一级分类 → 自身 + 子分类 id 集合
    final idsByTop = <int, Set<int>>{};
    for (final c in cats) {
      final topId = c.parentId ?? c.id;
      if (!metaByTop.containsKey(topId)) continue; // 父分类已删除的孤儿分类跳过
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
    result.sort((a, b) => b.amount.compareTo(a.amount));
    return result;
  }
}
