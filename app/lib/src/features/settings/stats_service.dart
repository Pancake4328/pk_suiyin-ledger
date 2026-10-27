import 'package:drift/drift.dart';

import '../../data/database.dart';

/// 统计信息聚合结果（三十三期 F5）。
///
/// 全部字段都来自 **SQL 聚合查询**（`count`/`min`/`max`/`sum`/`group by`），
/// **不含任何流水明细**，因此流水再多也不会把明细读进内存。
class StatsSnapshot {
  const StatsSnapshot({
    required this.totalCount,
    required this.earliest,
    required this.latest,
    required this.thisMonthLabel,
    required this.lastMonthLabel,
    required this.thisYearLabel,
    required this.thisMonthCount,
    required this.lastMonthCount,
    required this.thisYearCount,
    required this.monthly,
    required this.expenseGroups,
    required this.incomeGroups,
    required this.uncategorizedCount,
    required this.accounts,
    required this.incomeCount,
    required this.incomeTotal,
    required this.expenseCount,
    required this.expenseTotal,
    required this.ruleCount,
  });

  /// 全部流水条数。
  final int totalCount;

  /// 最早 / 最晚流水日期（无流水时为 null）。
  final DateTime? earliest;
  final DateTime? latest;

  /// 时间维度文案（如「2026 年 9 月」「2026 年」）。
  final String thisMonthLabel;
  final String lastMonthLabel;
  final String thisYearLabel;

  /// 本月 / 上月 / 本年条数。
  final int thisMonthCount;
  final int lastMonthCount;
  final int thisYearCount;

  /// 逐月条数（`yyyy-MM` → 条数），按月倒序。
  final List<MonthlyCount> monthly;

  /// 一级分类汇总（含子分类条数），支出 / 收入分开。
  final List<CategoryStatGroup> expenseGroups;
  final List<CategoryStatGroup> incomeGroups;

  /// 无分类流水的条数（调整/未分类等）。
  final int uncategorizedCount;

  /// 各账户流水条数（条数 > 0）。
  final List<AccountStat> accounts;

  /// 收入 / 支出合计笔数与金额（分）。
  final int incomeCount;
  final int incomeTotal;
  final int expenseCount;
  final int expenseTotal;

  /// 周期规则条数（源规则，`sid` 为空且 recurrence 合法）。
  final int ruleCount;
}

/// 单月条数。
class MonthlyCount {
  const MonthlyCount({required this.month, required this.count});

  /// `yyyy-MM`。
  final String month;
  final int count;
}

/// 一级分类汇总：自身 + 全部后代的条数，及直接子分类（各含其子树）条数。
class CategoryStatGroup {
  const CategoryStatGroup({
    required this.categoryId,
    required this.name,
    required this.icon,
    required this.count,
    required this.children,
  });

  final int categoryId;
  final String name;
  final String icon;

  /// 该一级分类自身 + 全部后代条数。
  final int count;

  /// 直接子分类（条数 = 该子分类自身 + 其后代）。
  final List<CategoryCount> children;
}

/// 子分类条数。
class CategoryCount {
  const CategoryCount({required this.name, required this.count});

  final String name;
  final int count;
}

/// 账户条数。
class AccountStat {
  const AccountStat({
    required this.id,
    required this.name,
    required this.count,
  });

  /// 账户 id（三十六期 F4：用于下钻到该账户的流水）。
  final int id;
  final String name;
  final int count;
}

/// 统计信息聚合服务（三十三期 F5）：只做聚合，不读明细。
class StatsService {
  StatsService(this.db);

  final AppDatabase db;

  Future<StatsSnapshot> load({required int journalId, DateTime? now}) async {
    final today = now ?? DateTime.now();
    final thisMonthStart = DateTime(today.year, today.month);
    final nextMonthStart = DateTime(today.year, today.month + 1);
    final lastMonthStart = DateTime(today.year, today.month - 1);
    final thisYearStart = DateTime(today.year);
    final nextYearStart = DateTime(today.year + 1);

    final totals = await _totals(journalId);
    final thisMonthCount =
        await _countRange(journalId, thisMonthStart, nextMonthStart);
    final lastMonthCount =
        await _countRange(journalId, lastMonthStart, thisMonthStart);
    final thisYearCount =
        await _countRange(journalId, thisYearStart, nextYearStart);
    final monthly = await _monthlyCounts(journalId, today.timeZoneOffset);
    final categoryCounts = await _categoryCounts(journalId);
    final categories = await (db.select(db.categories)
          ..where((c) => c.journalId.equals(journalId)))
        .get();
    final accountCounts = await _accountCounts(journalId);
    final accounts = await (db.select(db.accounts)
          ..where((a) => a.journalId.equals(journalId)))
        .get();
    final incomeExpense = await _incomeExpense(journalId);
    final ruleCount = await _ruleCount(journalId);
    final nullCategory = await _nullCategoryCount(journalId);

    final groups = _buildCategoryGroups(categories, categoryCounts);
    final accountStat = <AccountStat>[];
    for (final a in accounts) {
      final c = accountCounts[a.id] ?? 0;
      if (c > 0) accountStat.add(AccountStat(id: a.id, name: a.name, count: c));
    }
    accountStat.sort((a, b) => b.count.compareTo(a.count));

    final uncategorized = nullCategory +
        categoryCounts.entries
            .where((e) => !categories.any((c) => c.id == e.key))
            .fold<int>(0, (s, e) => s + e.value);

    return StatsSnapshot(
      totalCount: totals.count,
      earliest: totals.earliest,
      latest: totals.latest,
      thisMonthLabel: '${today.year} 年 ${today.month} 月',
      lastMonthLabel:
          '${lastMonthStart.year} 年 ${lastMonthStart.month} 月',
      thisYearLabel: '${today.year} 年',
      thisMonthCount: thisMonthCount,
      lastMonthCount: lastMonthCount,
      thisYearCount: thisYearCount,
      monthly: monthly,
      expenseGroups: groups.$1,
      incomeGroups: groups.$2,
      uncategorizedCount: uncategorized,
      accounts: accountStat,
      incomeCount: incomeExpense.incomeCount,
      incomeTotal: incomeExpense.incomeTotal,
      expenseCount: incomeExpense.expenseCount,
      expenseTotal: incomeExpense.expenseTotal,
      ruleCount: ruleCount,
    );
  }

  Future<({int count, DateTime? earliest, DateTime? latest})> _totals(
      int journalId) async {
    final countExpr = db.transactions.id.count();
    final minExpr = db.transactions.datetime.min();
    final maxExpr = db.transactions.datetime.max();
    final row = await (db.selectOnly(db.transactions)
          ..addColumns([countExpr, minExpr, maxExpr])
          ..where(db.transactions.journalId.equals(journalId)))
        .getSingle();
    return (
      count: row.read(countExpr) ?? 0,
      earliest: row.read(minExpr),
      latest: row.read(maxExpr),
    );
  }

  Future<int> _countRange(int journalId, DateTime start, DateTime end) async {
    final countExpr = db.transactions.id.count();
    final row = await (db.selectOnly(db.transactions)
          ..addColumns([countExpr])
          ..where(db.transactions.journalId.equals(journalId) &
              db.transactions.datetime.isBiggerOrEqualValue(start) &
              db.transactions.datetime.isSmallerThanValue(end)))
        .getSingle();
    return row.read(countExpr) ?? 0;
  }

  /// 逐月条数：一条 `group by strftime('%Y-%m', datetime + 本地时差)` 聚合查询。
  Future<List<MonthlyCount>> _monthlyCounts(
      int journalId, Duration offset) async {
    final seconds = offset.inSeconds;
    final modifier = seconds >= 0 ? '+$seconds seconds' : '$seconds seconds';
    final monthExpr = FunctionCallExpression<String>('strftime', [
      Variable.withString('%Y-%m'),
      FunctionCallExpression<String>('datetime', [
        db.transactions.datetime,
        Variable.withString('unixepoch'),
        Variable.withString(modifier),
      ]),
    ]);
    final countExpr = db.transactions.id.count();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([monthExpr, countExpr])
          ..where(db.transactions.journalId.equals(journalId))
          ..groupBy([monthExpr])
          ..orderBy([OrderingTerm.desc(monthExpr)]))
        .get();
    return [
      for (final row in rows)
        MonthlyCount(
          month: row.read(monthExpr) ?? '',
          count: row.read(countExpr) ?? 0,
        ),
    ];
  }

  /// 按 categoryId 分组的条数（不含 null 分类）。
  Future<Map<int, int>> _categoryCounts(int journalId) async {
    final cidExpr = db.transactions.categoryId;
    final countExpr = db.transactions.id.count();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([cidExpr, countExpr])
          ..where(db.transactions.journalId.equals(journalId))
          ..groupBy([cidExpr]))
        .get();
    final map = <int, int>{};
    for (final row in rows) {
      final id = row.read(cidExpr);
      if (id == null) continue;
      map[id] = row.read(countExpr) ?? 0;
    }
    return map;
  }

  /// 无分类流水的条数（category_id IS NULL，如调账）。
  Future<int> _nullCategoryCount(int journalId) async {
    final countExpr = db.transactions.id.count();
    final row = await (db.selectOnly(db.transactions)
          ..addColumns([countExpr])
          ..where(db.transactions.journalId.equals(journalId) &
              db.transactions.categoryId.isNull()))
        .getSingle();
    return row.read(countExpr) ?? 0;
  }

  Future<Map<int, int>> _accountCounts(int journalId) async {
    final aidExpr = db.transactions.accountId;
    final countExpr = db.transactions.id.count();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([aidExpr, countExpr])
          ..where(db.transactions.journalId.equals(journalId))
          ..groupBy([aidExpr]))
        .get();
    final map = <int, int>{};
    for (final row in rows) {
      final id = row.read(aidExpr);
      if (id == null) continue;
      map[id] = row.read(countExpr) ?? 0;
    }
    return map;
  }

  Future<({int incomeCount, int incomeTotal, int expenseCount, int expenseTotal})>
      _incomeExpense(int journalId) async {
    final countExpr = db.transactions.id.count();
    final sumExpr = db.transactions.amount.sum();
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([db.transactions.type, countExpr, sumExpr])
          ..where(db.transactions.journalId.equals(journalId) &
              db.transactions.type.isIn(const ['income', 'expense']))
          ..groupBy([db.transactions.type]))
        .get();
    var incomeCount = 0, incomeTotal = 0, expenseCount = 0, expenseTotal = 0;
    for (final row in rows) {
      final type = row.read(db.transactions.type);
      final c = row.read(countExpr) ?? 0;
      final s = row.read(sumExpr) ?? 0;
      if (type == 'income') {
        incomeCount = c;
        incomeTotal = s;
      } else if (type == 'expense') {
        expenseCount = c;
        expenseTotal = s;
      }
    }
    return (
      incomeCount: incomeCount,
      incomeTotal: incomeTotal,
      expenseCount: expenseCount,
      expenseTotal: expenseTotal,
    );
  }

  /// 周期规则条数：recurrence 合法且 `sid` 为空（源规则）的流水。
  Future<int> _ruleCount(int journalId) async {
    final sidExpr = FunctionCallExpression<int>('json_extract', [
      db.transactions.recurrence,
      Variable.withString(r'$.sid'),
    ]);
    final validExpr =
        FunctionCallExpression<int>('json_valid', [db.transactions.recurrence])
            .equals(1);
    final countExpr = db.transactions.id.count();
    final row = await (db.selectOnly(db.transactions)
          ..addColumns([countExpr])
          ..where(validExpr &
              sidExpr.isNull() &
              db.transactions.journalId.equals(journalId)))
        .getSingle();
    return row.read(countExpr) ?? 0;
  }

  /// 把「分类 → 条数」归并成「一级分类（含子树）+ 直接子分类（含各自子树）」。
  (List<CategoryStatGroup>, List<CategoryStatGroup>) _buildCategoryGroups(
    List<Category> categories,
    Map<int, int> counts,
  ) {
    final byId = {for (final c in categories) c.id: c};

    int? topAncestor(int id) {
      final seen = <int>{};
      var cur = id;
      while (true) {
        if (!seen.add(cur)) return null; // 成环
        final c = byId[cur];
        if (c == null) return null; // 孤儿
        if (c.parentId == null) return cur;
        if (!byId.containsKey(c.parentId)) return null;
        cur = c.parentId!;
      }
    }

    // 子树条数（记忆化）。
    final memo = <int, int>{};
    int subtree(int id) {
      final cached = memo[id];
      if (cached != null) return cached;
      var sum = counts[id] ?? 0;
      for (final c in categories) {
        if (c.parentId == id) sum += subtree(c.id);
      }
      memo[id] = sum;
      return sum;
    }

    List<CategoryStatGroup> build(String type) {
      final result = <CategoryStatGroup>[];
      for (final root in categories) {
        if (root.parentId != null || root.type != type) continue;
        final total = subtree(root.id);
        if (total == 0) continue;
        final children = <CategoryCount>[];
        for (final child in categories) {
          if (child.parentId != root.id) continue;
          final c = subtree(child.id);
          if (c > 0) children.add(CategoryCount(name: child.name, count: c));
        }
        children.sort((a, b) => b.count.compareTo(a.count));
        result.add(CategoryStatGroup(
          categoryId: root.id,
          name: root.name,
          icon: root.icon,
          count: total,
          children: children,
        ));
      }
      // 孤儿分类（父已删）：作为独立一级展示，避免条数丢失。
      for (final c in categories) {
        if (c.type != type) continue;
        if (c.parentId == null || byId.containsKey(c.parentId)) continue;
        if (topAncestor(c.id) != null) continue;
        final total = counts[c.id] ?? 0;
        if (total == 0) continue;
        result.add(CategoryStatGroup(
          categoryId: c.id,
          name: c.name,
          icon: c.icon,
          count: total,
          children: const [],
        ));
      }
      result.sort((a, b) => b.count.compareTo(a.count));
      return result;
    }

    return (build('expense'), build('income'));
  }
}
