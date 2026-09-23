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
      case 'daily':
        return _nextDaily(from);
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

  static DateTime _nextDaily(DateTime from) =>
      DateTime(from.year, from.month, from.day + 1, from.hour, from.minute,
          from.second, from.millisecond, from.microsecond);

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
    return _insertLike(tx, rec, next);
  }

  /// 冷启动检查：为所有「开启自动生成」的周期规则补齐到期记录。
  ///
  /// - 幂等：同一条「源流水 + 目标日期」已存在则不重复生成
  /// - 可连续补齐多期（如 App 数天未打开）
  /// - 每条规则最多补 [_maxCatchUp] 期，避免异常数据导致死循环
  /// - 返回本次生成的条数
  ///
  /// 与手动生成共用 [_catchUp] 同一实现（唯一一份到期判定/幂等逻辑）。
  Future<int> generateDueOnLaunch({DateTime? now}) async {
    final endOfToday = _endOfToday(now ?? DateTime.now());
    final rows = await db.select(db.transactions).get();
    var created = 0;
    // 只处理「源规则」且开启自动生成、启用中的规则。
    for (final source in rows) {
      final rec = Recurrence.fromJson(source.recurrence);
      if (rec == null || !rec.enabled || !rec.auto || rec.sid != null) {
        continue;
      }
      created += await _catchUp(source, rec, rows, endOfToday);
    }
    return created;
  }

  /// 手动触发**单条规则**的到期补齐（二十六期 F5）。
  ///
  /// - 与冷启动 [_catchUp] 同一实现：同一套「到期判定 + 幂等」规则；
  /// - 不要求 `auto`（手动入口可补从未自动生成的规则）；
  /// - 停用中的规则不生成；
  /// - 账户/分类已被删除时返回 [RuleGenerateOutcome.blockedReason]，**不静默**。
  Future<RuleGenerateOutcome> generateForRule(
    int ruleId, {
    DateTime? now,
  }) async {
    final endOfToday = _endOfToday(now ?? DateTime.now());
    final source = await (db.select(db.transactions)
          ..where((t) => t.id.equals(ruleId)))
        .getSingleOrNull();
    if (source == null) {
      throw StateError('流水不存在');
    }
    final rec = Recurrence.fromJson(source.recurrence);
    if (rec == null || rec.sid != null) {
      throw StateError('该流水未设周期规则');
    }
    if (!rec.enabled) {
      return const RuleGenerateOutcome(generated: 0, disabled: true);
    }
    final blocked = await _blockedReason(source);
    if (blocked != null) {
      return RuleGenerateOutcome(generated: 0, blockedReason: blocked);
    }
    final rows = await db.select(db.transactions).get();
    final created = await _catchUp(source, rec, rows, endOfToday);
    return RuleGenerateOutcome(generated: created);
  }

  /// 手动触发**全部规则**的到期补齐（二十六期 F5）。
  ///
  /// 逐条走 [generateForRule]，返回汇总（生成总数 + 无法生成的原因）。
  /// 未到期/已最新的规则计入 [BatchGenerateSummary.unchanged]。
  /// [journalId] 非空时只处理该账本的规则（与周期管理页当前账本一致）。
  Future<BatchGenerateSummary> generateAllDue({
    DateTime? now,
    int? journalId,
  }) async {
    final rows = await db.select(db.transactions).get();
    var created = 0;
    var unchanged = 0;
    var disabled = 0;
    final errors = <String>[];
    for (final source in rows) {
      if (journalId != null && source.journalId != journalId) continue;
      final rec = Recurrence.fromJson(source.recurrence);
      if (rec == null || rec.sid != null) continue;
      final outcome = await generateForRule(source.id, now: now);
      if (outcome.disabled) {
        disabled++;
      } else if (outcome.blockedReason != null) {
        errors.add('规则 #${source.id}：${outcome.blockedReason}');
      } else if (outcome.generated > 0) {
        created += outcome.generated;
      } else {
        unchanged++;
      }
    }
    return BatchGenerateSummary(
      created: created,
      unchanged: unchanged,
      disabled: disabled,
      errors: errors,
    );
  }

  /// 到期补齐核心：由「源规则」出发，沿已生成记录找到游标，
  /// 逐期生成到 [endOfToday] 为止，已存在的期次跳过（幂等）。
  Future<int> _catchUp(
    Transaction source,
    Recurrence rec,
    List<Transaction> rows,
    DateTime endOfToday,
  ) async {
    // 游标 = 同组（sid == source.id）中 datetime 最大者；无生成记录则用源规则本身。
    var cursor = source;
    for (final t in rows) {
      final r = Recurrence.fromJson(t.recurrence);
      if (r != null &&
          r.sid == source.id &&
          t.datetime.isAfter(cursor.datetime)) {
        cursor = t;
      }
    }
    var created = 0;
    for (var i = 0; i < _maxCatchUp; i++) {
      final next = nextDate(rec, cursor.datetime);
      // 只补「已到期」的期次（下一期时间不晚于今天 23:59:59）
      if (next.isAfter(endOfToday)) break;
      final exists = await (db.select(db.transactions)
            ..where((t) =>
                t.journalId.equals(cursor.journalId) &
                t.accountId.equals(cursor.accountId) &
                t.amount.equals(cursor.amount) &
                t.datetime.equals(next) &
                (cursor.categoryId == null
                    ? t.categoryId.isNull()
                    : t.categoryId.equals(cursor.categoryId!))))
          .getSingleOrNull();
      if (exists != null) {
        cursor = exists;
        continue;
      }
      cursor = await _insertLike(cursor, rec, next);
      created++;
    }
    return created;
  }

  /// 生成前置校验：账户/分类被删除时返回原因文案（否则 null）。
  Future<String?> _blockedReason(Transaction source) async {
    final account = await (db.select(db.accounts)
          ..where((a) => a.id.equals(source.accountId)))
        .getSingleOrNull();
    if (account == null) return '账户已删除，无法生成';
    final categoryId = source.categoryId;
    if (categoryId != null) {
      final category = await (db.select(db.categories)
            ..where((c) => c.id.equals(categoryId)))
          .getSingleOrNull();
      if (category == null) return '分类已删除，无法生成';
    }
    return null;
  }

  static DateTime _endOfToday(DateTime today) =>
      DateTime(today.year, today.month, today.day, 23, 59, 59);

  static const int _maxCatchUp = 120;

  /// 全部源规则（sid == null 且 recurrence 非空）；[journalId] 非空时只取该账本。
  Future<List<RecurrenceRuleView>> listRules({int? journalId}) async {
    final rows = await db.select(db.transactions).get();
    final result = <RecurrenceRuleView>[];
    for (final tx in rows) {
      final rec = Recurrence.fromJson(tx.recurrence);
      if (rec == null || rec.sid != null) continue;
      if (journalId != null && tx.journalId != journalId) continue;
      final children = rows
          .where((t) {
            final r2 = Recurrence.fromJson(t.recurrence);
            return r2 != null && r2.sid == tx.id;
          })
          .toList()
        ..sort((a, b) => b.datetime.compareTo(a.datetime));
      final cursor = children.isNotEmpty ? children.first : tx;
      result.add(RecurrenceRuleView(
        source: tx,
        rule: rec,
        generatedCount: children.length,
        nextDate: rec.enabled ? nextDate(rec, cursor.datetime) : null,
      ));
    }
    return result;
  }

  /// 某源规则已生成的记录（按日期倒序）
  Future<List<Transaction>> listGenerated(int ruleTxId) async {
    final rows = await db.select(db.transactions).get();
    final out = rows.where((t) {
      final r = Recurrence.fromJson(t.recurrence);
      return r != null && r.sid == ruleTxId;
    }).toList()
      ..sort((a, b) => b.datetime.compareTo(a.datetime));
    return out;
  }

  /// 启用/停用规则（保留其余字段）
  Future<void> setEnabled(int txId, bool enabled) async {
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (tx == null) throw StateError('流水不存在');
    final rec = Recurrence.fromJson(tx.recurrence);
    if (rec == null) throw StateError('该流水未设周期规则');
    await setRecurrence(
      txId,
      Recurrence(
        freq: rec.freq,
        day: rec.day,
        enabled: enabled,
        auto: rec.auto,
        sid: rec.sid,
      ),
    );
  }

  /// 删除某条「生成记录」（同时按账户重算余额）
  Future<void> deleteGenerated(int txId) async {
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (tx == null) return;
    final rec = Recurrence.fromJson(tx.recurrence);
    if (rec == null || rec.sid == null) {
      throw StateError('该流水不是周期生成的记录');
    }
    await (db.delete(db.transactions)..where((t) => t.id.equals(txId))).go();
    await recalcAccountBalances(db, tx.accountId);
  }

  /// 按源流水复制一条到 [next]（内部方法；generateNext 亦调用它）。
  Future<Transaction> _insertLike(
      Transaction tx, Recurrence rec, DateTime next) async {
    Transaction? created;
    await db.transaction(() async {
      final now = DateTime.now();
      // 生成记录都指向最初那条源规则：游标本身是源规则（其 rec.sid == null）→ 用其 id；
      // 游标已是生成记录 → 沿用其已有 sid。
      final cursorRec = Recurrence.fromJson(tx.recurrence);
      final sid = cursorRec?.sid ?? tx.id;
      final newRec = Recurrence(
        freq: rec.freq,
        day: rec.day,
        enabled: rec.enabled,
        auto: rec.auto,
        sid: sid,
      );
      final id = await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: tx.journalId,
              accountId: tx.accountId,
              type: tx.type,
              amount: tx.amount,
              categoryId: Value(tx.categoryId),
              datetime: next,
              note: Value(tx.note),
              recurrence: Value(jsonEncode(newRec.toJson())),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      await recalcAccountBalances(db, tx.accountId);
      created = await (db.select(db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
    });
    return created!;
  }
}

/// 一条周期规则的展示视图（源规则 + 统计）。
///
/// [source] 为源规则流水（sid == null），[rule] 为其解析后的规则；
/// [generatedCount] 为已生成记录条数，[nextDate] 为规则启用时的下次生成时间。
class RecurrenceRuleView {
  RecurrenceRuleView({
    required this.source,
    required this.rule,
    required this.generatedCount,
    required this.nextDate,
  });

  final Transaction source;
  final Recurrence rule;
  final int generatedCount;
  final DateTime? nextDate;
}

/// 单条规则手动生成的结果（二十六期 F5）。
class RuleGenerateOutcome {
  const RuleGenerateOutcome({
    required this.generated,
    this.disabled = false,
    this.blockedReason,
  });

  /// 本次生成的条数（0 表示没有到期期次或未生成）。
  final int generated;

  /// 规则已停用（跳过生成）。
  final bool disabled;

  /// 无法生成的原因（账户/分类被删除等），非空表示未生成。
  final String? blockedReason;

  /// 已是最新（无到期期次、无错误、未停用）。
  bool get isUpToDate => generated == 0 && !disabled && blockedReason == null;
}

/// 全部规则手动生成的汇总（二十六期 F5）。
class BatchGenerateSummary {
  const BatchGenerateSummary({
    required this.created,
    required this.unchanged,
    required this.disabled,
    required this.errors,
  });

  /// 生成的总条数。
  final int created;

  /// 无变化（已最新）的规则数。
  final int unchanged;

  /// 已停用被跳过的规则数。
  final int disabled;

  /// 无法生成的原因（每条含规则标识）。
  final List<String> errors;
}
