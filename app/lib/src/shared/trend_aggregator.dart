import 'package:drift/drift.dart' show ComparableExpr;
import 'package:suiyin_ledger/src/data/database.dart';

/// 聚合粒度：日 / 周（ISO 周一起点为桶起点，跨区间首尾的周按完整周输出）/ 月。
enum TrendGranularity { day, week, month }

/// 收支趋势聚合工具（M2.3 折线图使用）。
/// 按日/周/月分桶聚合某账本区间内的支出与收入，未命中数据的桶补齐 0，
/// 保证返回点数恒等于区间桶数（验收：趋势点数与聚合粒度一致）。
class TrendAggregator {
  const TrendAggregator._();

  /// 聚合某账本 [start, end]（两端含）的流水到按 [granularity] 切分的桶。
  /// 返回升序 TrendPoint 列表，每个点代表一个区间桶（bucket = 桶起点）。
  static Future<List<TrendPoint>> aggregate(
    AppDatabase db, {
    required int journalId,
    required DateTime start,
    required DateTime end,
    required TrendGranularity granularity,
  }) async {
    // 三十七期 F1：时间范围下推 SQL（只把区间内的行读进内存分桶）。
    final rows = await (db.select(db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..where((t) => t.datetime.isBiggerOrEqualValue(start))
          ..where((t) => t.datetime.isSmallerOrEqualValue(end)))
        .get();
    final sums = <DateTime, _Sum>{};
    for (final row in rows) {
      final sum = sums.putIfAbsent(_bucketStart(row.datetime, granularity), _Sum.new);
      if (row.type == 'expense') sum.expense += row.amount;
      if (row.type == 'income') sum.income += row.amount;
    }

    final result = <TrendPoint>[];
    var bucket = _bucketStart(start, granularity);
    final last = _bucketStart(end, granularity);
    while (!bucket.isAfter(last)) {
      final sum = sums[bucket];
      result.add(TrendPoint(
        bucket: bucket,
        expense: sum?.expense ?? 0,
        income: sum?.income ?? 0,
      ));
      bucket = _nextBucket(bucket, granularity);
    }
    return result;
  }

  /// 计算某个时间点所属桶的起点。
  /// - day：当日
  /// - week：所在 ISO 周周一（Dart weekday: 周一=1...周日=7）
  /// - month：所在月 1 日
  static DateTime _bucketStart(DateTime dt, TrendGranularity granularity) {
    switch (granularity) {
      case TrendGranularity.day:
        return DateTime(dt.year, dt.month, dt.day);
      case TrendGranularity.week:
        return DateTime(dt.year, dt.month, dt.day)
            .subtract(Duration(days: dt.weekday - 1));
      case TrendGranularity.month:
        return DateTime(dt.year, dt.month);
    }
  }

  /// 桶起点的下一个桶起点（越界由 Dart DateTime 自动进位）。
  static DateTime _nextBucket(DateTime bucket, TrendGranularity granularity) {
    switch (granularity) {
      case TrendGranularity.day:
        return DateTime(bucket.year, bucket.month, bucket.day + 1);
      case TrendGranularity.week:
        return bucket.add(const Duration(days: 7));
      case TrendGranularity.month:
        return DateTime(bucket.year, bucket.month + 1);
    }
  }
}

/// 趋势点：bucket = 桶起点；expense/income = 该桶对应类型的 SUM（单位：分）。
class TrendPoint {
  const TrendPoint({
    required this.bucket,
    required this.expense,
    required this.income,
  });

  final DateTime bucket;
  final int expense;
  final int income;
}

class _Sum {
  int expense = 0;
  int income = 0;
}