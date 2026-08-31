import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/shared/amount_format.dart';
import 'package:bookkeeping_app/src/shared/report_cache.dart';
import 'package:bookkeeping_app/src/shared/trend_aggregator.dart';

/// 某年某月的对比点（金额单位：分）。
class YearComparePoint {
  const YearComparePoint({
    required this.year,
    required this.month,
    required this.expense,
    required this.income,
  });

  final int year;
  final int month;
  final int expense;
  final int income;
}

/// 年度对比纯数据（可测试）：
/// 覆盖 [firstYear, lastYear] 每年 12 个月（无数据月补 0），
/// 并汇总末一年（今年）与上一年（去年）的总支出及增减百分比。
class YearCompareData {
  const YearCompareData({
    required this.firstYear,
    required this.lastYear,
    required this.points,
    required this.totalExpenseThisYear,
    required this.totalExpensePrevYear,
  });

  final int firstYear;
  final int lastYear;

  /// 区间内每月一点（共 (lastYear-firstYear+1)*12 点，升序）。
  final List<YearComparePoint> points;

  /// 末一年总支出（分）。
  final int totalExpenseThisYear;

  /// 前一年总支出（分）。
  final int totalExpensePrevYear;

  /// 今年 vs 去年 增减百分比（正为增、负为减）；去年总支出为 0 时返回 null。
  int? get changePercent {
    if (totalExpensePrevYear <= 0) return null;
    return ((totalExpenseThisYear - totalExpensePrevYear) * 100) ~/
        totalExpensePrevYear;
  }

  /// 是否存在任何数据（用于空态判断）。
  bool get hasData =>
      points.any((p) => p.expense != 0 || p.income != 0);

  /// 聚合 [startYear, endYear]（含两端）整年的月度数据。
  /// 复用 TrendAggregator month 粒度，空月自动补 0。
  static Future<YearCompareData> compute(
    AppDatabase db, {
    required int journalId,
    required int startYear,
    required int endYear,
  }) async {
    final points = await TrendAggregator.aggregate(
      db,
      journalId: journalId,
      start: DateTime(startYear, 1, 1),
      end: DateTime(endYear, 12, 31, 23, 59, 59, 999),
      granularity: TrendGranularity.month,
    );
    var thisYear = 0;
    var prevYear = 0;
    final result = <YearComparePoint>[];
    for (final p in points) {
      result.add(YearComparePoint(
        year: p.bucket.year,
        month: p.bucket.month,
        expense: p.expense,
        income: p.income,
      ));
      if (p.bucket.year == endYear) thisYear += p.expense;
      if (p.bucket.year == endYear - 1) prevYear += p.expense;
    }
    return YearCompareData(
      firstYear: startYear,
      lastYear: endYear,
      points: result,
      totalExpenseThisYear: thisYear,
      totalExpensePrevYear: prevYear,
    );
  }

  /// 取某年某月的点（找不到返回 null）。
  YearComparePoint? pointOf(int year, int month) {
    for (final p in points) {
      if (p.year == year && p.month == month) return p;
    }
    return null;
  }
}

/// 近 N 年月度收支对比柱状图（M2.5）：X 轴=月份（1~12），每年一组相邻柱，
/// 末一年深色（今年）/前一年浅色（去年），Y=金额（元），顶部展示「近 N 年总支出对比」。
/// 账本未选择或无数据时显示相应提示。
class YearCompareChart extends ConsumerStatefulWidget {
  const YearCompareChart({
    super.key,
    required this.journalId,
    this.years = 2,
  });

  /// 当前账本（null 表示未选择，显示提示）。
  final int? journalId;

  /// 对比年度数（默认近 2 年）。
  final int years;

  @override
  ConsumerState<YearCompareChart> createState() => _YearCompareChartState();
}

class _YearCompareChartState extends ConsumerState<YearCompareChart> {
  Future<YearCompareData> _load() {
    final now = DateTime.now();
    return cachedReportAggregate(
      reportCacheKey(
        'yearCompare-${widget.years}',
        widget.journalId!,
        year: now.year,
      ),
      () => YearCompareData.compute(
        ref.read(databaseProvider),
        journalId: widget.journalId!,
        startYear: now.year - (widget.years - 1),
        endYear: now.year,
      ),
    );
  }

  String _yearLabel(int offset) {
    if (offset == widget.years - 1) return '今年';
    if (offset == widget.years - 2) return '去年';
    final now = DateTime.now();
    return '${now.year - (widget.years - 1 - offset)}年';
  }

  Color _yearColor(int offset) {
    if (offset == widget.years - 1) return Colors.blue.shade700;
    if (offset == widget.years - 2) return Colors.blue.shade300;
    return Colors.blue.shade500;
  }

  @override
  Widget build(BuildContext context) {
    final journalId = widget.journalId;
    if (journalId == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('请先选择账本'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('年度对比', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            FutureBuilder<YearCompareData>(
              future: _load(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('加载失败：${snapshot.error}');
                }
                final data = snapshot.data;
                if (data == null) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }
                if (!data.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('暂无数据')),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _summary(context, data),
                    const SizedBox(height: 12),
                    SizedBox(height: 240, child: _chart(data)),
                    const SizedBox(height: 8),
                    _legend(context),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 顶部「近 N 年总支出对比」（今年 vs 去年 + 增减 %）。
  Widget _summary(BuildContext context, YearCompareData data) {
    final percent = data.changePercent;
    final percentText = percent == null
        ? '（去年无支出）'
        : '（${percent >= 0 ? '+' : ''}$percent%）';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '近 ${widget.years} 年总支出对比',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '今年 ${formatFen(data.totalExpenseThisYear)}'
          ' vs 去年 ${formatFen(data.totalExpensePrevYear)} $percentText',
          style: const TextStyle(
            color: Colors.blue,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  /// 分组柱状图：X = 每月一组（years 根相邻柱，旧年→新年），Y = 支出（元）。
  Widget _chart(YearCompareData data) {
    var maxExpense = 0;
    for (final p in data.points) {
      if (p.expense > maxExpense) maxExpense = p.expense;
    }
    final maxY = (maxExpense / 100) * 1.2;
    final barsPerGroup = widget.years;
    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxY > 0 ? maxY : 1,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (var month = 1; month <= 12; month++)
            BarChartGroupData(
              x: (month - 1) * barsPerGroup,
              barRods: [
                for (var offset = 0; offset < barsPerGroup; offset++)
                  BarChartRodData(
                    toY: (data
                                .pointOf(data.firstYear + offset, month)
                                ?.expense ??
                            0) /
                        100,
                    color: _yearColor(offset),
                    width: 10,
                  ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (value, meta) {
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    NumberFormat('#,##0').format(value),
                    style: const TextStyle(fontSize: 9),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: barsPerGroup.toDouble(),
              getTitlesWidget: (value, meta) {
                final index = value.round() ~/ barsPerGroup + 1;
                if (index < 1 || index > 12) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '$index',
                      style: const TextStyle(fontSize: 9),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 图例：每年（今年深色）对应颜色。
  Widget _legend(BuildContext context) {
    return Wrap(
      spacing: 16,
      children: [
        for (var offset = 0; offset < widget.years; offset++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration:
                    BoxDecoration(color: _yearColor(offset), shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Text(
                _yearLabel(offset),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
      ],
    );
  }
}