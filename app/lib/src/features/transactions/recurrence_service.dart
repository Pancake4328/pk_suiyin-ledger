import 'package:drift/drift.dart';

import 'dart:convert';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';
import 'recurrence.dart';

/// 重复记账服务：设置/取消周期规则、计算下一笔日期、生成下一笔（不做定时推送）。
class RecurrenceService {
  RecurrenceService(this.db);

  final AppDatabase db;

  /// 更新流水 recurrence（null=取消重复规则）。
  Future<void> setRecurrence(int txId, Recurrence? rec) async {
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (tx == null) {
      throw StateError('流水不存在');
    }
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
        updatedAt: Value(DateTime.now()),
        version: Value(tx.version + 1),
      ),
    );
  }

  /// 计算 rec 在 from 之后的第一笔日期；时间部分沿用 from 的时分秒。
  /// 月尾处理：目标月无对应日（如 31 日在 2 月）则用当月最后一天；
  /// 平年 2 月 29 日（229）退化为 2 月 28 日。
  static DateTime nextDate(Recurrence rec, DateTime from) {
    switch (rec.freq) {
      case 'weekly':
        return _nextWeekly(rec.day, from);
      case 'monthly':
        return _nextMonthly(rec.day, from);
      case 'yearly':
        return _nextYearly(rec.day, from);
      default:
        throw StateError('不支持的重复频次');
    }
  }

  static DateTime _nextWeekly(int weekday, DateTime from) {
    for (var i = 1; i <= 7; i++) {
      final d = DateTime(from.year, from.month, from.day + i);
      if (d.weekday == weekday) {
        return _withTime(d, from);
      }
    }
    throw StateError('周重复日非法');
  }

  static DateTime _nextMonthly(int monthDay, DateTime from) {
    // from 当月有效目标日（超过当月天数时用最后一天做「是否已过」的判据）。
    final fromMonthLast = DateTime(from.year, from.month + 1, 0).day;
    final effective = monthDay <= fromMonthLast ? monthDay : fromMonthLast;
    final targetMonth = from.day >= effective ? from.month + 1 : from.month;
    final d = _monthDate(from.year, targetMonth, monthDay);
    return _withTime(d, from);
  }

  static DateTime _nextYearly(int monthDay, DateTime from) {
    final month = monthDay ~/ 100;
    final day = monthDay % 100;
    final thisYearTarget = _yearDate(from.year, month, day);
    final fromDate = DateTime(from.year, from.month, from.day);
    return _withTime(
      fromDate.isBefore(thisYearTarget)
          ? thisYearTarget
          : _yearDate(from.year + 1, month, day),
      from,
    );
  }

  /// 目标月无 day 时用当月最后一天。
  static DateTime _monthDate(int year, int month, int day) {
    final last = DateTime(year, month + 1, 0).day;
    final d = day > last ? last : day;
    return DateTime(year, month, d);
  }

  /// 平年 2 月 29 日退化为 2 月 28 日。
  static DateTime _yearDate(int year, int month, int day) {
    final last = DateTime(year, month + 1, 0).day;
    final d = day > last ? last : day;
    return DateTime(year, month, d);
  }

  static DateTime _withTime(DateTime d, DateTime from) => DateTime(
        d.year,
        d.month,
        d.day,
        from.hour,
        from.minute,
        from.second,
        from.millisecond,
        from.microsecond,
      );

  /// 依据现有流水生成下一笔（复制 journalId/accountId/type/amount/categoryId/note，
  /// datetime=nextDate，recurrence 保留同规则，version=1）。
  Future<Transaction> generateNext(int txId) async {
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (tx == null) {
      throw StateError('流水不存在');
    }
    final rec = Recurrence.fromJson(tx.recurrence);
    if (rec == null) {
      throw StateError('该流水未设重复');
    }
    final next = nextDate(rec, tx.datetime);

    Transaction? created;
    await db.transaction(() async {
      final now = DateTime.now();
      final id = await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: tx.journalId,
              accountId: tx.accountId,
              type: tx.type,
              amount: tx.amount,
              categoryId: Value(tx.categoryId),
              datetime: next,
              note: Value(tx.note),
              recurrence: Value(jsonEncode(rec.toJson())),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      await recalcAccountBalance(db, tx.accountId);
      created = await (db.select(db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
    });
    return created!;
  }
}