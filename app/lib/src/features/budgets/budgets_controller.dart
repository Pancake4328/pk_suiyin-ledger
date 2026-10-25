import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/category_descendants.dart';
import '../../shared/category_display.dart';
import '../categories/categories_controller.dart' show CategoryNode;
import '../journals/journals_providers.dart';

enum BudgetPeriod {
  month('month'),
  quarter('quarter'),
  year('year');

  const BudgetPeriod(this.storage);

  final String storage;

  static BudgetPeriod parse(String value) => switch (value) {
        'month' => BudgetPeriod.month,
        'quarter' => BudgetPeriod.quarter,
        'year' => BudgetPeriod.year,
        _ => throw StateError('未知预算周期'),
      };

  String toStr() => storage;
}

enum BudgetStatus { healthy, warning, exceeded }

class BudgetBrief {
  const BudgetBrief({
    required this.id,
    required this.journalId,
    required this.categoryIds,
    required this.categoryName,
    required this.period,
    required this.amount,
    required this.periodStart,
    required this.recurring,
    required this.sort,
    this.endDate,
  });

  factory BudgetBrief.fromBudget(
      Budget budget, List<int> categoryIds, Map<int, String> names) {
    final isOverall = categoryIds.isEmpty;
    final label = isOverall
        ? '账本整体'
        : (categoryIds.map((c) => names[c] ?? '已删分类').join('、'));
    return BudgetBrief(
      id: budget.id,
      journalId: budget.journalId,
      categoryIds: categoryIds,
      categoryName: label,
      period: BudgetPeriod.parse(budget.period),
      amount: budget.amount,
      periodStart: budget.periodStart,
      recurring: budget.recurring,
      sort: budget.sort,
      endDate: budget.endDate,
    );
  }

  final int id;
  final int journalId;

  /// 覆盖分类集合（空=账本整体）。
  final List<int> categoryIds;
  final String categoryName;
  final BudgetPeriod period;
  final int amount;
  final DateTime periodStart;

  /// 是否循环（循环=每周期自动存在；不循环=仅 [endDate] 前有效或自定义区间）。
  final bool recurring;

  /// 拖拽排序值（整体预算不参与拖拽，其值不参与展示顺序）。
  final int sort;
  final DateTime? endDate;

  bool get isOverall => categoryIds.isEmpty;
}

/// 预算的**统计窗口**（三十四期 F1：唯一口径）。
///
/// - [start] 含、[end] 不含（半开区间），口径与 [BudgetsController.transactionsThisPeriod] 一致；
/// - [active] 表示"此刻是否落在该窗口内"：循环预算滚动后恒为当前段；
///   非循环预算过期后为 false（由 UI 收进「历史预算」分组，D2=C）。
class BudgetWindow {
  const BudgetWindow({
    required this.start,
    required this.end,
    required this.active,
  });

  final DateTime start;
  final DateTime end;
  final bool active;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  @override
  String toString() =>
      'BudgetWindow(${start.toIso8601String()} ~ ${end.toIso8601String()}, active: $active)';
}

class BudgetsController extends Notifier<List<BudgetBrief>> {
  static const int _maxAmount = 999999999;

  AppDatabase get _db => ref.read(databaseProvider);

  int? get _currentJournalId =>
      ref.read(journalsControllerProvider.notifier).currentJournalId;

  @override
  List<BudgetBrief> build() => const [];

  Future<void> load() async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    // 注意：load 仍按 id 升序（保持洞察页/主页等既有展示顺序不变）；
    // 管理页/后续展示顺序由 orderedForDisplay 依据 sort 计算。
    final rows = await (_db.select(_db.budgets)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    final rels = await (_db.select(_db.budgetCategories)).get();
    final relMap = <int, List<int>>{};
    for (final r in rels) {
      relMap.putIfAbsent(r.budgetId, () => []).add(r.categoryId);
    }
    final categories = await (_db.select(_db.categories)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    // 展示名统一为完整路径名（如「饮食-奶茶-蜜雪冰城」），与账单页/详情页口径一致。
    final names = buildCategoryPathNames(_categoryTree(categories));
    state = rows
        .map((b) =>
            BudgetBrief.fromBudget(b, relMap[b.id] ?? const [], names))
        .toList();
  }

  /// 由平铺分类行还原分类树，交给 [buildCategoryPathNames] 产出完整路径名。
  List<CategoryNode> _categoryTree(List<Category> categories) {
    final byParent = <int?, List<Category>>{};
    for (final c in categories) {
      byParent.putIfAbsent(c.parentId, () => []).add(c);
    }

    List<CategoryNode> build(int? parentId) => [
          for (final c in byParent[parentId] ?? const <Category>[])
            CategoryNode(c, build(c.id)),
        ];

    return build(null);
  }

  /// 创建预算。categoryIds 空=账本整体；多分类共享一条预算（如 吃+住）。
  Future<int> create({
    required int journalId,
    List<int>? categoryIds,
    required BudgetPeriod period,
    required int amount,
    DateTime? periodStart,
    bool recurring = true,
    DateTime? endDate,
  }) async {
    _validateAmount(amount);
    final cats = categoryIds ?? const <int>[];
    final effectiveCats = cats.toSet().toList()..sort();
    for (final c in effectiveCats) {
      await _requireCategory(journalId, c);
    }
    final isOverall = effectiveCats.isEmpty;
    await _ensureUnique(journalId, effectiveCats, period, null);
    if (!isOverall) {
      // 分类预算合计不得超过同周期整体预算（④反向校验见整体分支）
      await _checkCategoryVsOverall(journalId, period, amount, null);
    } else {
      // ④ 整体预算额度必须 ≥ 现有分类预算合计
      await _checkOverallVsCategories(journalId, period, amount, null);
    }
    final effectiveStart = periodStart ?? periodStartOf(period);
    final nextSort = await _nextSort(journalId, period);
    final id = await _db.into(_db.budgets).insert(BudgetsCompanion.insert(
          journalId: journalId,
          period: period.toStr(),
          amount: amount,
          periodStart: effectiveStart,
          recurring: Value(recurring),
          endDate: Value(endDate),
          sort: Value(nextSort),
        ));
    for (final c in effectiveCats) {
      await _db.into(_db.budgetCategories).insert(BudgetCategoriesCompanion.insert(
            budgetId: id,
            categoryId: c,
          ));
    }
    await load();
    return id;
  }

  Future<void> update(
    int id, {
    int? amount,
    BudgetPeriod? period,
    List<int>? categoryIds,
    bool? recurring,
    DateTime? endDate,
    DateTime? periodStart,
  }) async {
    final budget = await (_db.select(_db.budgets)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (budget == null) {
      throw StateError('预算不存在');
    }
    final newAmount = amount ?? budget.amount;
    _validateAmount(newAmount);
    final newPeriod = period ?? BudgetPeriod.parse(budget.period);
    final rels = await (_db.select(_db.budgetCategories)
          ..where((t) => t.budgetId.equals(id)))
        .get();
    final oldCats = [for (final r in rels) r.categoryId];
    final newCats = (categoryIds ?? oldCats).toSet().toList()..sort();
    for (final c in newCats) {
      await _requireCategory(budget.journalId, c);
    }
    final newIsOverall = newCats.isEmpty;
    await _ensureUnique(budget.journalId, newCats, newPeriod, id);
    if (!newIsOverall) {
      await _checkCategoryVsOverall(budget.journalId, newPeriod, newAmount, id);
    } else {
      await _checkOverallVsCategories(budget.journalId, newPeriod, newAmount, id);
    }
    final periodChanged = newPeriod != BudgetPeriod.parse(budget.period);
    await (_db.update(_db.budgets)..where((t) => t.id.equals(id)))
        .write(BudgetsCompanion(
      amount: amount == null ? const Value.absent() : Value(newAmount),
      period: period == null ? const Value.absent() : Value(newPeriod.toStr()),
      periodStart: periodStart != null
          ? Value(periodStart)
          : (periodChanged
              ? Value(periodStartOf(newPeriod))
              : const Value.absent()),
      recurring: recurring == null ? const Value.absent() : Value(recurring),
      endDate: endDate == null
          ? const Value.absent()
          : Value(endDate == budget.endDate ? endDate : endDate),
    ));
    if (categoryIds != null) {
      await (_db.delete(_db.budgetCategories)
            ..where((t) => t.budgetId.equals(id)))
          .go();
      for (final c in newCats) {
        await _db.into(_db.budgetCategories)
            .insert(BudgetCategoriesCompanion.insert(
          budgetId: id,
          categoryId: c,
        ));
      }
    }
    await load();
  }

  Future<void> delete(int id) async {
    final budget = await (_db.select(_db.budgets)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (budget == null) {
      throw StateError('预算不存在');
    }
    await (_db.delete(_db.budgets)..where((t) => t.id.equals(id))).go();
    await load();
  }

  /// 预算展示顺序的**唯一口径**（二十五期 F2/F3），三处共用：
  /// 预算管理页、洞察页预算区、主页「本月预算」卡。
  ///
  /// 规则：
  /// - **有总预算**：整体预算（[BudgetBrief.isOverall]）固定排第一（无论 sort 多少），
  ///   其内部按 id 升序；
  /// - 分类预算随后，按 [BudgetBrief.sort] 升序，sort 相同再按 id 升序兜底；
  /// - **无总预算**：直接返回按上述规则排序的分类预算，不插入占位项。
  static List<BudgetBrief> orderedForDisplay(List<BudgetBrief> budgets) {
    final overall = budgets.where((b) => b.isOverall).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final category = budgets.where((b) => !b.isOverall).toList()
      ..sort((a, b) {
        final bySort = a.sort.compareTo(b.sort);
        return bySort != 0 ? bySort : a.id.compareTo(b.id);
      });
    return [...overall, ...category];
  }

  /// 每个周期分组的 sort 区间基数（三十四期 F7）：月 0 / 季 1000 / 年 2000。
  ///
  /// 这样「单列 sort」即可同时表达**分组内顺序**与**分组先后**（洞察页/主页沿用它排序），
  /// 无需升 schema。每个分组最多容纳 1000 条预算，远超实际使用。
  static const int periodSortStride = 1000;

  static int sortBaseFor(BudgetPeriod period) => switch (period) {
        BudgetPeriod.month => 0,
        BudgetPeriod.quarter => periodSortStride,
        BudgetPeriod.year => periodSortStride * 2,
      };

  /// 按固定周期顺序（月 → 季 → 年）分组；空组不返回。
  static Map<BudgetPeriod, List<BudgetBrief>> groupedByPeriod(
      List<BudgetBrief> budgets) {
    final result = <BudgetPeriod, List<BudgetBrief>>{};
    for (final period in BudgetPeriod.values) {
      final list = budgets.where((b) => b.period == period).toList()
        ..sort((a, b) {
          final bySort = a.sort.compareTo(b.sort);
          return bySort != 0 ? bySort : a.id.compareTo(b.id);
        });
      if (list.isNotEmpty) result[period] = list;
    }
    return result;
  }

  /// 组内重排：只改动该周期分组内预算的 sort（基址 + 组内序号）。
  Future<void> reorderWithinPeriod(List<int> orderedIds, BudgetPeriod period) async {
    final base = sortBaseFor(period);
    await _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.budgets)
              ..where((t) => t.id.equals(orderedIds[i])))
            .write(BudgetsCompanion(sort: Value(base + i)));
      }
    });
    await load();
  }

  /// 按 [orderedIds] 的顺序重排当前账本的**分类预算**（整体预算不参与拖拽，固定第一）。
  ///
  /// 一次事务内写入 `sort = 下标`；[orderedIds] 中的 id 不存在时忽略写入。
  /// 兼容入口：把 [orderedIds] 按**所在周期分组**分别落到各自基址（组内序号从 0 起）。
  ///
  /// 三十四期 F7 起 sort 是「分组基址 + 组内序号」，因此这里不再写全局 0..n-1；
  /// 单周期场景行为与旧实现一致（月组基址 = 0）。
  Future<void> reorder(List<int> orderedIds) async {
    final rows = await _db.select(_db.budgets).get();
    final periodOf = {for (final r in rows) r.id: BudgetPeriod.parse(r.period)};
    final counters = <BudgetPeriod, int>{};
    await _db.transaction(() async {
      for (final id in orderedIds) {
        final period = periodOf[id];
        if (period == null) continue;
        final index = counters[period] ?? 0;
        counters[period] = index + 1;
        await (_db.update(_db.budgets)..where((t) => t.id.equals(id)))
            .write(BudgetsCompanion(sort: Value(sortBaseFor(period) + index)));
      }
    });
    await load();
  }

  /// 计算分类预算拖拽后的新 id 顺序：把 [oldIndex] 处的元素移动到 [newIndex]。
  ///
  /// 非法输入不产生错误数据：
  /// - [oldIndex] 越界 → 原顺序返回（移动被拒）；
  /// - [newIndex] 越界 → 夹取到 `[0, length]` 合法区间；
  /// - [ids] 为空 → 原样返回。
  static List<int> moveCategoryOrder(
    List<int> ids,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < 0 || oldIndex >= ids.length) return List<int>.of(ids);
    final result = List<int>.of(ids);
    final moved = result.removeAt(oldIndex);
    result.insert(newIndex.clamp(0, result.length), moved);
    return result;
  }

  void _validateAmount(int amount) {
    if (amount <= 0) {
      throw StateError('预算金额必须大于0');
    }
    if (amount > _maxAmount) {
      throw StateError('预算金额过大');
    }
  }

  /// 当前账本现有预算的最大 sort + 1（新建预算追加在末尾）。
  /// 新预算的 sort：落在**本周期分组**的末尾（基址 + 该组现有条数）。
  Future<int> _nextSort(int journalId, BudgetPeriod period) async {
    final base = sortBaseFor(period);
    final count = await (_db.selectOnly(_db.budgets)
          ..addColumns([_db.budgets.id.count()])
          ..where(_db.budgets.journalId.equals(journalId) &
              _db.budgets.period.equals(period.toStr())))
        .map((row) => row.read(_db.budgets.id.count()))
        .getSingle();
    return base + (count ?? 0);
  }

  Future<void> _requireCategory(int journalId, int categoryId) async {
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(categoryId)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
  }

  /// 唯一性：整体预算每周期一条；分类预算与同周期其他预算覆盖分类交集为空。
  Future<void> _ensureUnique(
    int journalId,
    List<int> categoryIds,
    BudgetPeriod period,
    int? excludeId,
  ) async {
    final rows = await (_db.select(_db.budgets)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    for (final row in rows) {
      if (excludeId != null && row.id == excludeId) continue;
      if (row.period != period.toStr()) continue;
      final rels = await (_db.select(_db.budgetCategories)
            ..where((t) => t.budgetId.equals(row.id)))
          .get();
      final otherCats = {for (final r in rels) r.categoryId};
      if (categoryIds.isEmpty) {
        if (otherCats.isEmpty) {
          throw StateError('同周期整体预算已存在');
        }
        continue;
      }
      if (otherCats.isEmpty) continue; // 其他整体预算不影响分类预算唯一性
      if (categoryIds.any(otherCats.contains)) {
        throw StateError('所选分类已有同周期预算（分类预算不可重叠）');
      }
    }
  }

  /// 分类预算合计不得超过同周期整体预算。
  Future<void> _checkCategoryVsOverall(
    int journalId,
    BudgetPeriod period,
    int newAmount,
    int? excludeId,
  ) async {
    final overall = await _findOverall(journalId, period);
    if (overall == null) return;
    final sum = await _categorySum(journalId, period, excludeId);
    if (sum + newAmount > overall.amount) {
      throw StateError(
          '分类预算合计不能超过整体预算（${_yuan(overall.amount)}），请先调整整体预算');
    }
  }

  /// ④ 整体预算额度必须 ≥ 现有分类预算合计。
  Future<void> _checkOverallVsCategories(
    int journalId,
    BudgetPeriod period,
    int overallAmount,
    int? excludeId,
  ) async {
    final sum = await _categorySum(journalId, period, excludeId);
    if (sum > overallAmount) {
      throw StateError(
          '整体预算（${_yuan(overallAmount)}）不能小于现有分类预算合计（${_yuan(sum)}），请先调小分类预算');
    }
  }

  Future<Budget?> _findOverall(int journalId, BudgetPeriod period) async {
    final rows = await (_db.select(_db.budgets)
          ..where((t) =>
              t.journalId.equals(journalId) & t.period.equals(period.toStr())))
        .get();
    for (final row in rows) {
      final rels = await (_db.select(_db.budgetCategories)
            ..where((t) => t.budgetId.equals(row.id)))
          .get();
      if (rels.isEmpty) return row; // 无关联分类=整体
    }
    return null;
  }

  /// 同周期全部分类预算金额合计（excludeId 排除自身）。
  Future<int> _categorySum(
      int journalId, BudgetPeriod period, int? excludeId) async {
    final rows = await (_db.select(_db.budgets)
          ..where((t) =>
              t.journalId.equals(journalId) & t.period.equals(period.toStr())))
        .get();
    var sum = 0;
    for (final row in rows) {
      if (excludeId != null && row.id == excludeId) continue;
      final rels = await (_db.select(_db.budgetCategories)
            ..where((t) => t.budgetId.equals(row.id)))
          .get();
      if (rels.isEmpty) continue; // 整体预算不计入分类合计
      sum += row.amount;
    }
    return sum;
  }

  String _yuan(int fen) {
    final v = fen / 100;
    return v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toStringAsFixed(2);
  }

  /// 指定周期的当前段起点：月=当月1日、季=当季首月1日、年=当年1月1日。
  static DateTime periodStartOf(BudgetPeriod period, [DateTime? now]) {
    final today = now ?? DateTime.now();
    return switch (period) {
      BudgetPeriod.month => DateTime(today.year, today.month, 1),
      BudgetPeriod.quarter =>
        DateTime(today.year, ((today.month - 1) ~/ 3) * 3 + 1, 1),
      BudgetPeriod.year => DateTime(today.year, 1, 1),
    };
  }

  /// 周期终点（不含）：一律按**首日锚**推进，避免月末/闰年溢出。
  static DateTime _periodEndOf(BudgetPeriod period, DateTime start) =>
      switch (period) {
        BudgetPeriod.month => DateTime(start.year, start.month + 1, 1),
        BudgetPeriod.quarter => DateTime(start.year, start.month + 3, 1),
        BudgetPeriod.year => DateTime(start.year + 1, 1, 1),
      };

  /// 次日零点（用于把"结束日期（含当天）"转成半开区间终点）。
  static DateTime _nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);

  /// 预算的**统计窗口唯一口径**（三十四期 F1）。
  ///
  /// - **循环预算**（`recurring == true`）：以落库 [BudgetBrief.periodStart] 为锚，
  ///   按整周期**滚动**到"包含今天"的那一段（月/季/年各自滚动）→ 换月/换季/换年自动清零 ✓；
  ///   若锚点在未来（尚未开始的预算），窗口停在锚点段且 `active == false`。
  /// - **非循环预算**（`recurring == false`）：固定窗口 `[periodStart, endDate]`；
  ///   `endDate` 缺失时按一个周期长；`endDate` **含当天**（内部转成次日零点）。
  ///   今天不在窗口内 → `active == false`（UI 收进「历史预算」）。
  static BudgetWindow windowOf(BudgetBrief budget, {DateTime? now}) {
    final at = now ?? DateTime.now();
    if (budget.recurring) {
      var start = periodStartOf(budget.period, budget.periodStart);
      // 向前滚动到包含 today 的周期段（上限保护：约 200 年）。
      var guard = 0;
      while (!at.isBefore(_periodEndOf(budget.period, start)) && guard < 2400) {
        start = _periodEndOf(budget.period, start);
        guard++;
      }
      final end = _periodEndOf(budget.period, start);
      return BudgetWindow(
        start: start,
        end: end,
        active: !at.isBefore(start),
      );
    }
    final start = DateTime(
      budget.periodStart.year,
      budget.periodStart.month,
      budget.periodStart.day,
    );
    final end = budget.endDate == null
        ? _periodEndOf(budget.period, start)
        : _nextDay(budget.endDate!);
    return BudgetWindow(
      start: start,
      end: end,
      active: !at.isBefore(start) && at.isBefore(end),
    );
  }

  /// 当前是否处于预算窗口内（供 UI 分组 / 预警判断复用 [windowOf]）。
  static bool isActiveNow(BudgetBrief budget, {DateTime? now}) =>
      windowOf(budget, now: now).active;

  /// 当前周期内覆盖分类集合的**支出流水**（时间倒序）。
  ///
  /// 口径（二十五期 F1 / 二十六期 F3），与 [spentThisPeriod] 完全一致：
  /// - [categoryIds] 为空 = 整体预算 = 该周期**全部支出**；
  /// - [categoryIds] 非空 = 分类预算，含**该分类 + 其全部后代（子 / 孙 / …）**的支出；
  /// - 无分类归属（`categoryId == null`）的支出不计入任何分类预算，只计入整体预算；
  /// - 周期区间 `[periodStart, 下一期起点)`：**含起点、不含终点**（终点归属下一周期）；
  /// - 仅统计 `expense`（收入/转账不计入预算消耗）。
  ///
  /// 「预算流水」页直接复用本函数渲染，保证**列表金额合计 == [spentThisPeriod]**。
  static Future<List<Transaction>> transactionsThisPeriod(
    AppDatabase db, {
    required int journalId,
    required List<int> categoryIds,
    required BudgetPeriod period,
    required DateTime periodStart,
    DateTime? periodEnd,
  }) async {
    final end = periodEnd ?? _periodEndOf(period, periodStart);

    // 分类预算：先把覆盖分类向下展开为「自身 + 全部后代」集合；整体预算不过滤。
    Set<int>? scope;
    if (categoryIds.isNotEmpty) {
      final cats = await (db.select(db.categories)
            ..where((c) => c.journalId.equals(journalId)))
          .get();
      final parentOf = {for (final c in cats) c.id: c.parentId};
      scope = descendantCategoryIds(categoryIds, parentOf);
    }

    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.datetime),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    return [
      for (final row in rows)
        if (row.type == 'expense' &&
            (scope == null || scope.contains(row.categoryId)) &&
            !row.datetime.isBefore(periodStart) &&
            row.datetime.isBefore(end))
          row,
    ];
  }

  /// 当前周期内覆盖分类集合的支出 SUM（口径见 [transactionsThisPeriod]）。
  static Future<int> spentThisPeriod(
    AppDatabase db, {
    required int journalId,
    required List<int> categoryIds,
    required BudgetPeriod period,
    required DateTime periodStart,
    DateTime? periodEnd,
  }) async {
    final rows = await transactionsThisPeriod(
      db,
      journalId: journalId,
      categoryIds: categoryIds,
      period: period,
      periodStart: periodStart,
      periodEnd: periodEnd,
    );
    var sum = 0;
    for (final row in rows) {
      sum += row.amount;
    }
    return sum;
  }

  static BudgetStatus statusOf(int spent, int amount) {
    if (amount <= 0) return BudgetStatus.exceeded;
    if (spent >= amount) return BudgetStatus.exceeded;
    if (spent * 5 >= amount * 4) return BudgetStatus.warning;
    return BudgetStatus.healthy;
  }
}
