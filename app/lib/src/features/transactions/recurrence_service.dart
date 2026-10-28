import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';
import 'recurrence.dart';

/// 重复记账服务：设置/取消周期规则、计算下一笔日期、生成下一笔（不做定时推送）。
class RecurrenceService {
  RecurrenceService(this.db);

  final AppDatabase db;

  /// 三十八期 F4：最近一次「启动自动补齐」的失败原因（null = 上次成功/未执行）。
  /// 写入 SharedPreferences，供周期规则页展示，避免失败被静默吞掉。
  static const String lastErrorKey = 'recurrence_last_error';

  static Future<void> recordLastError(String? message) async {
    final prefs = await SharedPreferences.getInstance();
    if (message == null) {
      await prefs.remove(lastErrorKey);
    } else {
      await prefs.setString(lastErrorKey, message);
    }
  }

  static Future<String?> readLastError() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(lastErrorKey);
  }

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
  ///
  /// 三十三期 F2：算出的下一期**晚于今天 23:59:59 时不生成**，抛出带明确提示的
  /// [StateError]（口径与批量/自动补齐一致，统一走 [_endOfToday]）。
  Future<Transaction> generateNext(int txId, {DateTime? now}) async {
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
    if (!_isDue(next, _endOfToday(now ?? DateTime.now()))) {
      throw StateError('下一期为 ${_formatDate(next)}，尚未到期，暂不生成');
    }
    return _insertLike(tx, rec, next);
  }

  /// yyyy-MM-dd（供「尚未到期」提示文案使用）。
  static String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// 冷启动检查：为所有「开启自动生成」的周期规则补齐到期记录。
  ///
  /// - 幂等：同一条「源流水 + 目标日期」已存在则不重复生成
  /// - 可连续补齐多期（如 App 数天未打开），**不再有 120 条上限**
  /// - 一次性预取流水/账户/分类，规则循环内复用；批量事务写入
  /// - 返回本次生成的条数
  ///
  /// 与手动生成共用 [_catchUp] 同一实现（唯一一份到期判定/幂等逻辑）。
  Future<int> generateDueOnLaunch({DateTime? now}) async {
    final endOfToday = _endOfToday(now ?? DateTime.now());
    final prefetch = await _Prefetch.load(db);
    final plans = <_GeneratePlan>[];
    // 只处理「源规则」且开启自动生成、启用中的规则。
    for (final source in prefetch.rows) {
      final rec = Recurrence.fromJson(source.recurrence);
      if (rec == null || !rec.enabled || !rec.auto || rec.sid != null) {
        continue;
      }
      plans.add(_GeneratePlan(source, rec));
    }
    final perPlan = await _runPlans(plans, endOfToday, prefetch);
    return perPlan.fold<int>(0, (sum, n) => sum + n);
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
    /// 每生成一批回调一次（已生成条数）。
    void Function(int generated)? onProgress,
    /// 返回 true 时中止（已生成的期次保留，后续可续）。
    bool Function()? shouldCancel,
    /// 单次上限（防极端数据量卡死）；到上限提前结束并保留可续。
    int maxCount = 5000,
  }) async {
    final endOfToday = _endOfToday(now ?? DateTime.now());
    final prefetch = await _Prefetch.load(db);
    final source = prefetch.byId[ruleId];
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
    final blocked = _blockedReason(source, prefetch);
    if (blocked != null) {
      return RuleGenerateOutcome(generated: 0, blockedReason: blocked);
    }
    final perPlan = await _runPlans(
      [_GeneratePlan(source, rec)],
      endOfToday,
      prefetch,
      onProgress: onProgress,
      shouldCancel: shouldCancel,
      maxCount: maxCount,
    );
    return RuleGenerateOutcome(
        generated: perPlan.isEmpty ? 0 : perPlan.first);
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
    final endOfToday = _endOfToday(now ?? DateTime.now());
    final prefetch = await _Prefetch.load(db);
    final plans = <_GeneratePlan>[];
    var disabled = 0;
    final errors = <String>[];
    for (final source in prefetch.rows) {
      if (journalId != null && source.journalId != journalId) continue;
      final rec = Recurrence.fromJson(source.recurrence);
      if (rec == null || rec.sid != null) continue;
      if (!rec.enabled) {
        disabled++;
        continue;
      }
      final blocked = _blockedReason(source, prefetch);
      if (blocked != null) {
        errors.add('规则 #${source.id}：$blocked');
        continue;
      }
      plans.add(_GeneratePlan(source, rec));
    }
    final perPlan = await _runPlans(plans, endOfToday, prefetch);
    var created = 0;
    var unchanged = 0;
    for (final n in perPlan) {
      if (n > 0) {
        created += n;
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

  /// 批量执行生成计划：逐期追加到 [_GenerationSink]，达到 [_generationBatchSize]
  /// 自动落库并让出事件循环；全部完成后对受影响账户一次性重算余额。
  /// 返回每个计划各自生成的条数（顺序与 [plans] 一致）。
  Future<List<int>> _runPlans(
    List<_GeneratePlan> plans,
    DateTime endOfToday,
    _Prefetch prefetch, {
    void Function(int generated)? onProgress,
    bool Function()? shouldCancel,
    int maxCount = 5000,
  }) async {
    // 三十八期 F2：记录生成前的最大 id；生成完成后据此定位"最早的一条新流水"，
    // 作为余额增量重算的起点（不必从账户第一笔开始）。
    final maxIdExpr = db.transactions.id.max();
    final maxIdBefore = (await (db.selectOnly(db.transactions)
              ..addColumns([maxIdExpr]))
            .getSingle())
        .read(maxIdExpr) ??
        0;
    final sink = _GenerationSink(db);
    final perPlan = <int>[];
    for (final plan in plans) {
      perPlan.add(await _catchUp(
        plan.source,
        plan.rule,
        endOfToday,
        prefetch,
        sink,
        onProgress: onProgress,
        shouldCancel: shouldCancel,
        maxCount: maxCount,
      ));
    }
    await sink.flush();
    // 三十八期 F2：全部落库后，对每个受影响账户做**一次**余额重算；
    // 起点 = 该账户 id > 生成前最大 id 的流水中 (datetime, id) 最小的一条。
    for (final accountId in sink.affectedAccounts) {
      final anchorRows = await (db.select(db.transactions)
            ..where((t) =>
                t.accountId.equals(accountId) & t.id.isBiggerThanValue(maxIdBefore))
            ..orderBy([
              (t) => OrderingTerm.asc(t.datetime),
              (t) => OrderingTerm.asc(t.id),
            ])
            ..limit(1))
          .get();
      await recalcAccountBalances(
        db,
        accountId,
        fromTransactionId: anchorRows.isEmpty ? null : anchorRows.first.id,
      );
    }
    return perPlan;
  }

  /// 到期补齐核心：由「源规则」出发，沿已生成记录找到游标，
  /// 逐期生成到 [endOfToday] 为止，已存在的期次跳过（幂等）。
  ///
  /// - **无 120 条上限**：循环到下一期超出 [endOfToday]；[nextDate] 严格递增
  ///   必然终止（daily/weekly/monthly/yearly 均前进）。
  /// - 存在性判断走 [_Prefetch] 内存去重键，不再逐期查库；
  ///   写入经 [_GenerationSink] 批量事务落库、批间让出事件循环。
  Future<int> _catchUp(
    Transaction source,
    Recurrence rec,
    DateTime endOfToday,
    _Prefetch prefetch,
    _GenerationSink sink, {
    void Function(int generated)? onProgress,
    bool Function()? shouldCancel,
    int maxCount = 5000,
  }) async {
    // 游标 = 同组（sid == source.id）中 datetime 最大者；无生成记录则用源规则本身。
    var cursorDate = source.datetime;
    final children = prefetch.childrenBySid[source.id];
    if (children != null) {
      for (final t in children) {
        if (t.datetime.isAfter(cursorDate)) cursorDate = t.datetime;
      }
    }
    final now = DateTime.now();
    var created = 0;
    while (true) {
      final next = nextDate(rec, cursorDate);
      // 只补「已到期」的期次（下一期时间不晚于今天 23:59:59，与单条入口同一判定）
      if (!_isDue(next, endOfToday)) break;
      if (prefetch.exists(
        source.journalId,
        source.accountId,
        source.amount,
        next,
        source.categoryId,
      )) {
        cursorDate = next;
        continue;
      }
      await sink.add(_companionLike(source, rec, next, now), source.accountId);
      prefetch.markInserted(
        source.journalId,
        source.accountId,
        source.amount,
        next,
        source.categoryId,
      );
      cursorDate = next;
      created++;
      if (onProgress != null && created % 200 == 0) {
        onProgress(created);
      }
      if (created >= maxCount) break; // 单次上限（幂等可续）
      if (shouldCancel?.call() ?? false) break;
    }
    onProgress?.call(created);
    return created;
  }

  /// 生成前置校验：账户/分类被删除时返回原因文案（否则 null）。
  String? _blockedReason(Transaction source, _Prefetch prefetch) {
    if (!prefetch.accountIds.contains(source.accountId)) {
      return '账户已删除，无法生成';
    }
    final categoryId = source.categoryId;
    if (categoryId != null && !prefetch.categoryIds.contains(categoryId)) {
      return '分类已删除，无法生成';
    }
    return null;
  }

  static DateTime _endOfToday(DateTime today) =>
      DateTime(today.year, today.month, today.day, 23, 59, 59);

  /// 唯一「是否已到期」判定：下一期不晚于 [endOfToday]（今天 23:59:59）才生成。
  ///
  /// 单条 [generateNext] 与批量/自动 [_catchUp] 共用本判定，保证口径一致
  /// （三十三期 F2：任何入口都不得产生未来账单）。
  static bool _isDue(DateTime next, DateTime endOfToday) =>
      !next.isAfter(endOfToday);

  /// 全部源规则（sid == null 且 recurrence 非空）；[journalId] 非空时只取该账本。
  ///
  /// 三十三期 F1：**只做聚合统计**——规则行与每条规则的「生成条数 / 合计金额 /
  /// 最新生成日期」分别由 SQL 聚合查询取得，**不把生成明细读进内存**。
  /// 生成明细改由 [listGeneratedPage] 按规则、分页按需读取。
  Future<List<RecurrenceRuleView>> listRules({int? journalId}) async {
    final sidExpr = _jsonField<int>(r'$.sid');
    var ruleCond = _jsonValid() & sidExpr.isNull();
    if (journalId != null) {
      ruleCond = ruleCond & db.transactions.journalId.equals(journalId);
    }
    final ruleRows = await (db.select(db.transactions)
          ..where((_) => ruleCond)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

    final aggregates = await _aggregateByRule(journalId: journalId);

    final result = <RecurrenceRuleView>[];
    for (final tx in ruleRows) {
      final rec = Recurrence.fromJson(tx.recurrence);
      if (rec == null || rec.sid != null) continue;
      final agg = aggregates[tx.id];
      final latest = agg?.latest;
      final cursor = (latest != null && latest.isAfter(tx.datetime))
          ? latest
          : tx.datetime;
      result.add(RecurrenceRuleView(
        source: tx,
        rule: rec,
        generatedCount: agg?.count ?? 0,
        generatedTotal: agg?.total ?? 0,
        nextDate: rec.enabled ? nextDate(rec, cursor) : null,
      ));
    }
    return result;
  }

  /// json_valid(recurrence)：过滤掉空串/非法 JSON，避免 json_extract 抛错。
  Expression<bool> _jsonValid() =>
      FunctionCallExpression<int>('json_valid', [db.transactions.recurrence])
          .equals(1);

  /// json_extract(recurrence, [path]) 的 SQL 表达式。
  Expression<T> _jsonField<T extends Object>(String path) =>
      FunctionCallExpression<T>('json_extract', [
        db.transactions.recurrence,
        Variable.withString(path),
      ]);

  /// 按 sid 聚合每条规则生成记录：条数 / 合计金额 / 最新日期（单条 group by）。
  Future<Map<int, _RuleAggregate>> _aggregateByRule({int? journalId}) async {
    final sidExpr = _jsonField<int>(r'$.sid');
    final countExpr = db.transactions.id.count();
    final totalExpr = db.transactions.amount.sum();
    final latestExpr = db.transactions.datetime.max();
    var cond = _jsonValid() & sidExpr.isNotNull();
    if (journalId != null) {
      cond = cond & db.transactions.journalId.equals(journalId);
    }
    final rows = await (db.selectOnly(db.transactions)
          ..addColumns([sidExpr, countExpr, totalExpr, latestExpr])
          ..where(cond)
          ..groupBy([sidExpr]))
        .get();
    final map = <int, _RuleAggregate>{};
    for (final row in rows) {
      final sid = row.read(sidExpr);
      if (sid == null) continue;
      map[sid] = _RuleAggregate(
        count: row.read(countExpr) ?? 0,
        total: row.read(totalExpr) ?? 0,
        latest: row.read(latestExpr),
      );
    }
    return map;
  }

  /// 某源规则已生成记录的**一页**（按日期倒序，SQL `LIMIT/OFFSET` 分页）。
  ///
  /// 只读取该规则的明细行，其余规则与非周期流水不进入内存。
  Future<List<Transaction>> listGeneratedPage(
    int ruleTxId, {
    required int limit,
    int offset = 0,
  }) async {
    final sidExpr = _jsonField<int>(r'$.sid');
    return (db.select(db.transactions)
          ..where((_) => _jsonValid() & sidExpr.equals(ruleTxId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.datetime),
            (t) => OrderingTerm.desc(t.id),
          ])
          ..limit(limit, offset: offset))
        .get();
  }

  /// 某源规则生成记录的聚合统计（条数 + 合计金额），**不读取明细**。
  Future<RuleGeneratedStats> generatedStats(int ruleTxId) async {
    final sidExpr = _jsonField<int>(r'$.sid');
    final countExpr = db.transactions.id.count();
    final totalExpr = db.transactions.amount.sum();
    final row = await (db.selectOnly(db.transactions)
          ..addColumns([countExpr, totalExpr])
          ..where(sidExpr.equals(ruleTxId)))
        .getSingle();
    return RuleGeneratedStats(
      count: row.read(countExpr) ?? 0,
      total: row.read(totalExpr) ?? 0,
    );
  }

  /// 兼容旧调用：某源规则已生成的记录（按日期倒序）。
  ///
  /// 全量读取，仅供小数据量场景与既有测试；管理页/二级页一律走
  /// [listGeneratedPage] / [generatedStats] 的按需查询。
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

  /// 构造与源流水同字段、datetime=[next] 的批量插入 companion。
  ///
  /// 生成记录都指向最初那条源规则：源规则 rec.sid == null → 用其 id；
  /// 游标已是生成记录时沿用其已有 sid（批量路径始终以源规则为入参）。
  static TransactionsCompanion _companionLike(
    Transaction source,
    Recurrence rec,
    DateTime next,
    DateTime now,
  ) {
    final sid = Recurrence.fromJson(source.recurrence)?.sid ?? source.id;
    final newRec = Recurrence(
      freq: rec.freq,
      day: rec.day,
      enabled: rec.enabled,
      auto: rec.auto,
      sid: sid,
    );
    return TransactionsCompanion.insert(
      journalId: source.journalId,
      accountId: source.accountId,
      type: source.type,
      amount: source.amount,
      categoryId: Value(source.categoryId),
      datetime: next,
      note: Value(source.note),
      recurrence: Value(jsonEncode(newRec.toJson())),
      createdAt: now,
      updatedAt: now,
      version: const Value(1),
    );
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

/// 每批写入条数；批间 `await Future.delayed(Duration.zero)` 让出事件循环。
const int _generationBatchSize = 200;

/// 一条待执行的生成计划（源规则 + 解析后的规则）。
class _GeneratePlan {
  const _GeneratePlan(this.source, this.rule);

  final Transaction source;
  final Recurrence rule;
}

/// 一次性预取的数据：生成循环内复用，避免每条规则/每一期重复全表查询。
class _Prefetch {
  _Prefetch({
    required this.rows,
    required this.byId,
    required this.childrenBySid,
    required this.existingKeys,
    required this.accountIds,
    required this.categoryIds,
  });

  /// 全部流水（生成只读一次全表）。
  final List<Transaction> rows;

  /// id → 流水，供按规则 id 定位源流水。
  final Map<int, Transaction> byId;

  /// sid → 该规则已生成的记录（用于求游标）。
  final Map<int, List<Transaction>> childrenBySid;

  /// 幂等去重键集合（journalId|accountId|amount|datetime|cid）。
  final Set<String> existingKeys;

  final Set<int> accountIds;
  final Set<int> categoryIds;

  /// 流水 / 账户 / 分类各查询一次。
  ///
  /// 三十七期 F2：流水查询**只取带周期规则的**（`recurrence IS NOT NULL`：
  /// 规则源本身 + 已生成的实例）。生成幂等去重只需要这两类行，
  /// 手工录入的普通流水不可能与"规则生成实例"键冲突（实例一定带 recurrence）。
  static Future<_Prefetch> load(AppDatabase db) async {
    final rows = await (db.select(db.transactions)
          ..where((t) => t.recurrence.isNotNull()))
        .get();
    final byId = <int, Transaction>{};
    final childrenBySid = <int, List<Transaction>>{};
    final existingKeys = <String>{};
    for (final t in rows) {
      byId[t.id] = t;
      existingKeys.add(_key(
          t.journalId, t.accountId, t.amount, t.datetime, t.categoryId));
      final sid = Recurrence.fromJson(t.recurrence)?.sid;
      if (sid != null) {
        childrenBySid.putIfAbsent(sid, () => <Transaction>[]).add(t);
      }
    }
    final accounts = await db.select(db.accounts).get();
    final categories = await db.select(db.categories).get();
    return _Prefetch(
      rows: rows,
      byId: byId,
      childrenBySid: childrenBySid,
      existingKeys: existingKeys,
      accountIds: {for (final a in accounts) a.id},
      categoryIds: {for (final c in categories) c.id},
    );
  }

  static String _key(int journalId, int accountId, int amount,
          DateTime datetime, int? categoryId) =>
      '$journalId|$accountId|$amount|${datetime.microsecondsSinceEpoch}|'
      '${categoryId ?? 'null'}';

  /// 该「源流水字段 + 目标日期」是否已存在（幂等键）。
  bool exists(int journalId, int accountId, int amount, DateTime datetime,
          int? categoryId) =>
      existingKeys.contains(
          _key(journalId, accountId, amount, datetime, categoryId));

  /// 本轮新生成后登记去重键，避免同轮内重复。
  void markInserted(int journalId, int accountId, int amount,
          DateTime datetime, int? categoryId) =>
      existingKeys.add(
          _key(journalId, accountId, amount, datetime, categoryId));
}

/// 批量写入缓冲：达到 [_generationBatchSize] 条即在一个事务内批量 insert，
/// 并在批间让出事件循环；全程只记录一次受影响账户用于收尾重算余额。
class _GenerationSink {
  _GenerationSink(this.db);

  final AppDatabase db;
  final List<TransactionsCompanion> _buffer = [];
  final Set<int> affectedAccounts = {};


  Future<void> add(TransactionsCompanion companion, int accountId) async {
    _buffer.add(companion);
    affectedAccounts.add(accountId);
    if (_buffer.length >= _generationBatchSize) {
      await flush();
    }
  }

  Future<void> flush() async {
    if (_buffer.isEmpty) return;
    final batch = List<TransactionsCompanion>.of(_buffer);
    _buffer.clear();
    await db.transaction(() async {
      await db.batch((b) => b.insertAll(db.transactions, batch));
    });
    // 批间让出事件循环，保证大量期次生成时 UI 不卡。
    await Future<void>.delayed(Duration.zero);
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
    this.generatedTotal = 0,
  });

  final Transaction source;
  final Recurrence rule;
  final int generatedCount;

  /// 该规则已生成记录的**合计金额**（分，未带方向符号；方向由源流水 type 决定）。
  /// 三十三期 F1：由聚合查询得到，不加载明细。
  final int generatedTotal;

  final DateTime? nextDate;
}

/// 某规则生成记录的聚合统计（条数 + 合计金额），由 SQL 聚合直接得到。
class RuleGeneratedStats {
  const RuleGeneratedStats({required this.count, required this.total});

  final int count;
  final int total;
}

/// 内部：单条规则的聚合中间结果。
class _RuleAggregate {
  const _RuleAggregate({
    required this.count,
    required this.total,
    required this.latest,
  });

  final int count;
  final int total;
  final DateTime? latest;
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
