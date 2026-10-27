import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/report_cache.dart';
import '../../shared/ui/persistent_line_chart.dart';
import '../../shared/trend_aggregator.dart';
import '../../shared/ui/section_card.dart';

/// 收支趋势折线图：按日/周/月粒度聚合某账本区间，绘制支出（蓝）/收入（绿）双序列折线，
/// 顶部展示区间总支出/总收入，无数据时显示「暂无数据」。
class TrendChart extends ConsumerStatefulWidget {
  const TrendChart({
    super.key,
    required this.journalId,
    required this.start,
    required this.end,
  });

  /// 当前账本（null 表示未选择，显示提示）。
  final int? journalId;

  /// 统计区间起点（含）。
  final DateTime start;

  /// 统计区间终点（含）。
  final DateTime end;

  @override
  ConsumerState<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends ConsumerState<TrendChart> {
  late Future<List<TrendPoint>> _future;

  /// 区间自适应聚合粒度：≤35 天按日（原「仅日」）；更长按周；超一年按月，避免点过密空白。
  TrendGranularity get _granularity {
    final days = widget.end.difference(widget.start).inDays + 1;
    if (days <= 35) return TrendGranularity.day;
    if (days <= 400) return TrendGranularity.week;
    return TrendGranularity.month;
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(TrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.journalId != widget.journalId ||
        oldWidget.start != widget.start ||
        oldWidget.end != widget.end) {
      _future = _load(); // 月份/区间/账本变化时重载（修复切月后仍显示旧空态）
    }
  }

  Future<List<TrendPoint>> _load() {
    final journalId = widget.journalId;
    if (journalId == null) {
      return Future.value(const <TrendPoint>[]);
    }
    return cachedReportAggregate(
      'trend-${_granularity.name}-$journalId-${widget.start.microsecondsSinceEpoch}-${widget.end.microsecondsSinceEpoch}',
      () => TrendAggregator.aggregate(
        ref.read(databaseProvider),
        journalId: journalId,
        start: widget.start,
        end: widget.end,
        granularity: _granularity,
      ),
    );
  }

  /// X 轴日期 label 格式（十一期 R1：去掉年份，避免横轴挤压）：
  /// 日/周 = M/d（如 9/12），月 = M月（如 9月）。
  String _xLabel(DateTime bucket) {
    switch (_granularity) {
      case TrendGranularity.day:
      case TrendGranularity.week:
        return DateFormat('M/d').format(bucket);
      case TrendGranularity.month:
        return DateFormat('M月').format(bucket);
    }
  }

  @override
  Widget build(BuildContext context) {
    final journalId = widget.journalId;
    if (journalId == null) {
      return const SectionCard(child: Text('请先选择账本'));
    }
    return SectionCard(
      title: '收支趋势',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<List<TrendPoint>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('加载失败：${snapshot.error}');
              }
              final points = snapshot.data;
              if (points == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                );
              }
              if (points.every((p) => p.expense == 0 && p.income == 0)) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('暂无数据')),
                );
              }
              final expense =
                  points.fold<int>(0, (sum, p) => sum + p.expense);
              final income =
                  points.fold<int>(0, (sum, p) => sum + p.income);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '总支出 ${formatFen(expense)}',
                        style: const TextStyle(
                          color: Colors.blue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '总收入 ${formatFen(income)}',
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(height: 240, child: _chart(points)),
                  const SizedBox(height: 8),
                  _legend(context),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _chart(List<TrendPoint> points) {
    final maxY = ([
      for (final p in points) p.expense / 100,
      for (final p in points) p.income / 100,
    ].reduce((a, b) => a > b ? a : b)) * 1.2;
    final yInterval =
        (maxY / 4) > 1 ? (maxY / 4).floorToDouble() : 1.0;
    // 横轴标签数量按粒度收敛：日/周最多 5 个、月最多 7 个，避免日期挤在一起
    final maxXLabels = _granularity == TrendGranularity.month ? 7 : 5;
    final xInterval =
        (points.length / maxXLabels).ceil().clamp(1, points.length);
    return PersistentLineChart(
      data: LineChartData(
        minX: 0,
        maxX: (points.length - 1).toDouble(),
        minY: 0,
        maxY: maxY > 0 ? maxY : 1,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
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
              interval: yInterval,
              getTitlesWidget: (value, meta) {
                final yuanFormat = NumberFormat('#,##0');
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    yuanFormat.format(value),
                    style: const TextStyle(fontSize: 9),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: xInterval.toDouble(),
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if (index < 0 || index >= points.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _xLabel(points[index].bucket),
                      style: const TextStyle(fontSize: 9),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        // 三十六期 F5：点选常显（松手仍显示），文案带日期与两条线数值。
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => [
              for (final s in spots)
                LineTooltipItem(
                  '${_xLabel(points[s.spotIndex].bucket)} '
                  '${s.barIndex == 0 ? '支出' : '收入'} '
                  '${formatFen((s.y * 100).round())}',
                  TextStyle(
                    color: s.barIndex == 0 ? Colors.blue : Colors.green,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].expense / 100),
            ],
            color: Colors.blue,
            barWidth: 2,
            isCurved: false,
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].income / 100),
            ],
            color: Colors.green,
            barWidth: 2,
            isCurved: false,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context) {
    return Row(
      children: [
        _legendDot(Colors.blue),
        const SizedBox(width: 4),
        Text('支出', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 16),
        _legendDot(Colors.green),
        const SizedBox(width: 4),
        Text('收入', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _legendDot(Color color) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}