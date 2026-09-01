import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/report_cache.dart';
import '../../shared/trend_aggregator.dart';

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
  TrendGranularity _granularity = TrendGranularity.day;

  late Future<List<TrendPoint>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<TrendPoint>> _load() {
    final journalId = widget.journalId;
    if (journalId == null) {
      return Future.value(const <TrendPoint>[]);
    }
    return cachedReportAggregate(
      reportCacheKey(
        'trend-${_granularity.name}',
        journalId,
        year: widget.start.year,
        month: widget.start.month,
      ),
      () => TrendAggregator.aggregate(
        ref.read(databaseProvider),
        journalId: journalId,
        start: widget.start,
        end: widget.end,
        granularity: _granularity,
      ),
    );
  }

  /// X 轴日期 label 格式：日=y-MM-dd、周=MM-dd、月=yyyy-MM。
  String _xLabel(DateTime bucket) {
    switch (_granularity) {
      case TrendGranularity.day:
        return DateFormat('y-MM-dd').format(bucket);
      case TrendGranularity.week:
        return DateFormat('MM-dd').format(bucket);
      case TrendGranularity.month:
        return DateFormat('yyyy-MM').format(bucket);
    }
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
            Text(
              '收支趋势',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SegmentedButton<TrendGranularity>(
              segments: const [
                ButtonSegment(
                  value: TrendGranularity.day,
                  label: Text('日'),
                ),
                ButtonSegment(
                  value: TrendGranularity.week,
                  label: Text('周'),
                ),
                ButtonSegment(
                  value: TrendGranularity.month,
                  label: Text('月'),
                ),
              ],
              selected: {_granularity},
              onSelectionChanged: (selection) => setState(() {
                _granularity = selection.first;
                _future = _load();
              }),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<TrendPoint>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('加载失败：${snapshot.error}');
                }
                final points = snapshot.data;
                if (points == null) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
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
    final xInterval = (points.length / 8).ceil().clamp(1, points.length);
    return LineChart(
      LineChartData(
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
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].expense / 100),
            ],
            color: Colors.blue,
            barWidth: 2,
            isCurved: true,
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].income / 100),
            ],
            color: Colors.green,
            barWidth: 2,
            isCurved: true,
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