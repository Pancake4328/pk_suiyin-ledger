import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../journals/journals_providers.dart';

class GoalsController extends Notifier<List<Goal>> {
  static const int _maxTarget = 999999999;

  AppDatabase get _db => ref.read(databaseProvider);

  int? get _currentJournalId =>
      ref.read(journalsControllerProvider.notifier).currentJournalId;

  @override
  List<Goal> build() => const [];

  Future<void> load() async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    state = await (_db.select(_db.goals)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  Future<int> create({
    required int journalId,
    required String name,
    required int targetAmount,
    DateTime? deadline,
    String icon = '🎯',
    int? accountId,
  }) async {
    _validateTarget(targetAmount);
    final id = await _db.into(_db.goals).insert(GoalsCompanion.insert(
          journalId: journalId,
          name: name,
          targetAmount: targetAmount,
          deadline: Value(deadline),
          icon: Value(icon),
          createdAt: Value(DateTime.now()),
          accountId: Value(accountId),
        ));
    await load();
    return id;
  }

  Future<void> update(
    int id, {
    String? name,
    int? targetAmount,
    DateTime? deadline,
    String? icon,
    int? accountId,
  }) async {
    final goal = await (_db.select(_db.goals)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (goal == null) {
      throw StateError('目标不存在');
    }
    final newTarget = targetAmount ?? goal.targetAmount;
    _validateTarget(newTarget);
    await (_db.update(_db.goals)..where((t) => t.id.equals(id)))
        .write(GoalsCompanion(
      name: name == null ? const Value.absent() : Value(name),
      targetAmount:
          targetAmount == null ? const Value.absent() : Value(newTarget),
      deadline: deadline == null ? const Value.absent() : Value(deadline),
      icon: icon == null ? const Value.absent() : Value(icon),
      accountId: accountId == null ? const Value.absent() : Value(accountId),
    ));
    await load();
  }

  Future<void> delete(int id) async {
    final goal = await (_db.select(_db.goals)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (goal == null) {
      throw StateError('目标不存在');
    }
    await (_db.delete(_db.goals)..where((t) => t.id.equals(id))).go();
    await load();
  }

  void _validateTarget(int targetAmount) {
    if (targetAmount <= 0) {
      throw StateError('目标金额必须大于0');
    }
    if (targetAmount > _maxTarget) {
      throw StateError('目标金额过大');
    }
  }

  /// 目标进度：目标账户在「创建日 → 截止日（含）」内的 income/transfer_in 合计。
  static Future<int> progress(
    AppDatabase db,
    int goalId, {
    required int journalId,
    int? accountId,
  }) async {
    final goal = await (db.select(db.goals)..where((t) => t.id.equals(goalId)))
        .getSingleOrNull();
    if (goal == null) return 0;
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    var sum = 0;
    for (final row in rows) {
      if (row.type != 'income' && row.type != 'transfer_in') continue;
      if (goal.accountId != null && row.accountId != goal.accountId) continue;
      if (row.datetime.isBefore(goal.createdAt)) continue;
      if (goal.deadline != null && row.datetime.isAfter(goal.deadline!)) continue;
      sum += row.amount;
    }
    return sum;
  }

  static double ratio(int progress, int target) {
    if (target <= 0) return 0;
    return (progress / target).clamp(0.0, 1.0);
  }
}