import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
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
    required this.categoryId,
    required this.categoryName,
    required this.period,
    required this.amount,
    required this.periodStart,
  });

  factory BudgetBrief.fromBudget(Budget budget, String? categoryName) =>
      BudgetBrief(
        id: budget.id,
        journalId: budget.journalId,
        categoryId: budget.categoryId,
        categoryName: budget.categoryId == null
            ? '账本整体'
            : (categoryName ?? '已删除分类'),
        period: BudgetPeriod.parse(budget.period),
        amount: budget.amount,
        periodStart: budget.periodStart,
      );

  final int id;
  final int journalId;
  final int? categoryId;
  final String categoryName;
  final BudgetPeriod period;
  final int amount;
  final DateTime periodStart;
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
    final rows = await (_db.select(_db.budgets)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    final categories = await (_db.select(_db.categories)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final categoryNames = <int, String>{
      for (final c in categories) c.id: c.name,
    };
    state = rows
        .map((b) => BudgetBrief.fromBudget(b, categoryNames[b.categoryId]))
        .toList();
  }

  Future<int> create({
    required int journalId,
    int? categoryId,
    required BudgetPeriod period,
    required int amount,
    DateTime? periodStart,
  }) async {
    _validateAmount(amount);
    if (categoryId != null) {
      await _requireCategory(journalId, categoryId);
      // 分类预算合计不得超过同周期整体预算
      await _checkCategoryVsOverall(journalId, period, amount, null);
    }
    await _ensureUnique(journalId, categoryId, period, null);
    final effectiveStart = periodStart ?? periodStartOf(period);
    final id = await _db.into(_db.budgets).insert(BudgetsCompanion.insert(
          journalId: journalId,
          categoryId: Value(categoryId),
          period: period.toStr(),
          amount: amount,
          periodStart: effectiveStart,
        ));
    await load();
    return id;
  }

  Future<void> update(
    int id, {
    int? amount,
    BudgetPeriod? period,
    int? categoryId,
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
    final newCategoryId = categoryId ?? budget.categoryId;
    if (newCategoryId != null) {
      await _requireCategory(budget.journalId, newCategoryId);
      await _checkCategoryVsOverall(
          budget.journalId, newPeriod, newAmount, id);
    }
    await _ensureUnique(budget.journalId, newCategoryId, newPeriod, id);
    final periodChanged = newPeriod != BudgetPeriod.parse(budget.period);
    await (_db.update(_db.budgets)..where((t) => t.id.equals(id)))
        .write(BudgetsCompanion(
      amount: amount == null ? const Value.absent() : Value(newAmount),
      period: period == null ? const Value.absent() : Value(newPeriod.toStr()),
      categoryId:
          categoryId == null ? const Value.absent() : Value(newCategoryId),
      periodStart: periodChanged ? Value(periodStartOf(newPeriod)) : const Value.absent(),
    ));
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

  void _validateAmount(int amount) {
    if (amount <= 0) {
      throw StateError('预算金额必须大于0');
    }
    if (amount > _maxAmount) {
      throw StateError('预算金额过大');
    }
  }

  Future<void> _requireCategory(int journalId, int categoryId) async {
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(categoryId)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
  }

  Future<void> _ensureUnique(
    int journalId,
    int? categoryId,
    BudgetPeriod period,
    int? excludeId,
  ) async {
    final rows = await (_db.select(_db.budgets)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    for (final row in rows) {
      if (excludeId != null && row.id == excludeId) continue;
      if (row.categoryId != categoryId) continue;
      if (row.period != period.toStr()) continue;
      throw StateError('同范围预算已存在');
    }
  }

  /// 分类预算合计不得超过该账本同周期整体预算（categoryId 为空的整体预算）。
  /// 无整体预算时不限制（此时总预算=分类合计）。
  Future<void> _checkCategoryVsOverall(
    int journalId,
    BudgetPeriod period,
    int newAmount,
    int? excludeId,
  ) async {
    final overall = await (_db.select(_db.budgets)
          ..where((t) =>
              t.journalId.equals(journalId) &
              t.categoryId.isNull() &
              t.period.equals(period.toStr())))
        .getSingleOrNull();
    if (overall == null) return; // 无整体预算，不限制
    final cats = await (_db.select(_db.budgets)
          ..where((t) =>
              t.journalId.equals(journalId) &
              t.categoryId.isNotNull() &
              t.period.equals(period.toStr())))
        .get();
    var sum = newAmount;
    for (final b in cats) {
      if (b.id == excludeId) continue;
      sum += b.amount;
    }
    if (sum > overall.amount) {
      throw StateError(
          '分类预算合计不能超过整体预算（${_yuan(overall.amount)}），请先调整整体预算');
    }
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
      BudgetPeriod.quarter => DateTime(
          today.year, ((today.month - 1) ~/ 3) * 3 + 1, 1),
      BudgetPeriod.year => DateTime(today.year, 1, 1),
    };
  }

  /// [start, end) 区间：月=1 月、季=3 月、年=1 年。
  static DateTime _periodEnd(BudgetPeriod period, DateTime start) =>
      switch (period) {
        BudgetPeriod.month => DateTime(start.year, start.month + 1, start.day),
        BudgetPeriod.quarter => DateTime(start.year, start.month + 3, start.day),
        BudgetPeriod.year => DateTime(start.year + 1, start.month, start.day),
      };

  /// 当前周期内对应范围支出 SUM（categ 为空=账本整体用全部支出；非空=该分类）。
  static Future<int> spentThisPeriod(
    AppDatabase db, {
    required int journalId,
    required int? categoryId,
    required BudgetPeriod period,
    required DateTime periodStart,
  }) async {
    final end = _periodEnd(period, periodStart);
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    var sum = 0;
    for (final row in rows) {
      if (row.type != 'expense') continue;
      if (categoryId != null && row.categoryId != categoryId) continue;
      if (row.datetime.isBefore(periodStart) || !row.datetime.isBefore(end)) {
        continue;
      }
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