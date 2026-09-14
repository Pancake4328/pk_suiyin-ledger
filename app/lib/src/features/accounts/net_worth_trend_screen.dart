import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../transactions/transactions_providers.dart';

/// 净值趋势页（T2）：近 12 个月净资产净流入累计折线（期初 0 + 逐月 income−expense 差额累计）。
class NetWorthTrendScreen extends ConsumerWidget {
  const NetWorthTrendScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txs = ref.watch(transactionsControllerProvider);
    final now = DateTime.now();
    final labels = <String>[];
    final values = <double>[];
    var acc = 0.0;
    for (var i = 11; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i);
      labels.add(DateFormat('MM月').format(m));
      var diff = 0.0;
      for (final t in txs) {
        if (t.datetime.year != m.year || t.datetime.month != m.month) continue;
        if (t.type == 'income' || t.type == 'transfer_in') {
          diff += t.amount / 100;
        } else if (t.type == 'expense' || t.type == 'transfer_out') {
          diff -= t.amount / 100;
        }
      }
      acc += diff;
      values.add(acc);
    }
    final maxV = values.fold<double>(0, (a, b) => b.abs() > a ? b.abs() : a);
    return Scaffold(
      appBar: AppBar(title: const Text('净值趋势')),
      body: values.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.show_chart,
                title: '暂无数据',
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: SectionCard(
                title: '近 12 月净资产累计（元）',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('最新：${formatFen((values.last * 100).round())}',
                        style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 16),
                    SizedBox(
                    height: 320,
                    child: LineChart(
                      LineChartData(
                        minX: 0,
                        maxX: (values.length - 1).toDouble(),
                        minY: -maxV * 1.15,
                        maxY: maxV * 1.15,
                        gridData: const FlGridData(drawVerticalLine: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          leftTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 32,
                              interval: 1,
                              getTitlesWidget: (value, meta) {
                                final i = value.round();
                                if (i < 0 || i >= labels.length) {
                                  return const SizedBox.shrink();
                                }
                                return SideTitleWidget(
                                  meta: meta,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(labels[i],
                                        style: const TextStyle(fontSize: 9)),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < values.length; i++)
                                FlSpot(i.toDouble(), values[i]),
                            ],
                            color: Colors.teal,
                            barWidth: 2,
                            isCurved: false,
                            belowBarData: BarAreaData(
                                show: true,
                                color: Colors.teal.withValues(alpha: 0.1)),
                            dotData: const FlDotData(show: false),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              ),
            ),
    );
  }
}