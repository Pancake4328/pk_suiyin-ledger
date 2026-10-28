import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/net_worth_aggregator.dart';
import '../../shared/time_range_selector.dart';
import '../../shared/ui/empty_state.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import '../../shared/ui/persistent_line_chart.dart';
import '../../shared/ui/section_card.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_providers.dart';

/// 净值趋势页（T2）：可选 周/月/年/自定义 范围的真实净资产折线。
///
/// 口径与 `balance_calculator` 一致：某时点净资产 = 所有账户余额之和；
/// 历史时点由当前 Σ balance 反向扣除其后流水差额得到（见 NetWorthAggregator）。
class NetWorthTrendScreen extends ConsumerStatefulWidget {
  const NetWorthTrendScreen({super.key});

  @override
  ConsumerState<NetWorthTrendScreen> createState() =>
      _NetWorthTrendScreenState();
}

class _NetWorthTrendScreenState extends ConsumerState<NetWorthTrendScreen> {
  // 默认「本月」，与从账户/资产页进入的月度语境一致。
  DateRange _range = resolveRange(RangePreset.month, DateTime.now());

  /// 预设范围对应的中文说明（标题/文案用）。
  String get _rangeLabel => switch (_range.preset) {
        RangePreset.week => '本周',
        RangePreset.month => '本月',
        RangePreset.year => '今年',
        RangePreset.custom => '所选区间',
      };

  @override
  Widget build(BuildContext context) {
    final accountBriefs = ref.watch(accountsControllerProvider);
    // 三十七期 F2：历史净值需要全量历史 → 按需查库（autoDispose，离开即释放）。
    final journalId =
        ref.watch(journalsControllerProvider.notifier).currentJournalId;
    final txBriefs = journalId == null
        ? const <TransactionBrief>[]
        : (ref.watch(fullHistoryTransactionsProvider(journalId)).valueOrNull ??
            const <TransactionBrief>[]);
    final now = DateTime.now();
    final spanDays = _range.end.difference(_range.start).inDays;
    final monthly = _range.preset == RangePreset.year ||
        spanDays > NetWorthAggregator.monthlyThresholdDays;
    final series = NetWorthAggregator.rangeSeriesFast(
      accounts: [for (final a in accountBriefs) _accountOf(a)],
      txs: [for (final t in txBriefs) _txOf(t)],
      start: _range.start,
      end: _range.end,
      now: now,
      monthly: monthly,
    );

    final selector = RangePresetSelector(
      range: _range,
      onChanged: (r) => setState(() => _range = r),
    );

    if (accountBriefs.isEmpty || series.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('净值趋势')),
        body: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.gapPage,
            vertical: 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              selector,
              const Expanded(
                child: Center(
                  child: EmptyState(icon: Icons.show_chart, title: '暂无数据'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final labels = [
      for (final p in series)
        monthly
            ? DateFormat('MM月').format(p.at)
            : DateFormat('M/d').format(p.at),
    ];
    final values = [for (final p in series) p.netWorth / 100];
    var minV = values.reduce((a, b) => a < b ? a : b);
    var maxV = values.reduce((a, b) => a > b ? a : b);
    final double pad;
    if (maxV == minV) {
      pad = maxV.abs() * 0.1 == 0 ? 1 : maxV.abs() * 0.1;
    } else {
      pad = (maxV - minV) * 0.08;
    }
    minV -= pad;
    maxV += pad;
    final showZero = minV <= 0 && maxV >= 0;
    final labelInterval =
        values.length <= 10 ? 1 : (values.length / 6).ceil();

    return Scaffold(
      appBar: AppBar(title: const Text('净值趋势')),
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gapPage,
          vertical: 16,
        ),
        children: [
          selector,
          const SizedBox(height: 8),
          SectionCard(
            title: '$_rangeLabel净资产（元）',
            subtitle: '最新：${formatFen(series.last.netWorth)}',
            child: SizedBox(
              height: 320,
              child: PersistentLineChart(
                data: LineChartData(
                  minX: 0,
                  maxX: (values.length - 1).toDouble(),
                  minY: minV,
                  maxY: maxV,
                  gridData: const FlGridData(drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      if (showZero)
                        HorizontalLine(
                          y: 0,
                          color: Colors.grey.withValues(alpha: 0.7),
                          strokeWidth: 1,
                          dashArray: [4, 4],
                        ),
                    ],
                  ),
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
                        interval: labelInterval.toDouble(),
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
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipItems: (spots) => [
                        for (final s in spots)
                          LineTooltipItem(
                            '金额（元）${formatFen((s.y * 100).round())}',
                            const TextStyle(color: Colors.white, fontSize: 11),
                          ),
                      ],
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
          ),
        ],
      ),
    );
  }
}

Account _accountOf(AccountBrief a) => Account(
      id: a.id,
      journalId: a.journalId,
      name: a.name,
      type: a.type,
      initialBalance: a.initialBalance,
      balance: a.balance,
      icon: a.icon,
      color: a.color,
      active: a.active,
      note: a.note,
    );

Transaction _txOf(TransactionBrief t) => Transaction(
      id: t.id,
      journalId: t.journalId,
      accountId: t.accountId,
      type: t.type,
      amount: t.amount,
      categoryId: t.categoryId,
      datetime: t.datetime,
      note: t.note,
      transferPairId: t.transferPairId,
      recurrence: t.recurrence,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
      version: 1,
    );
