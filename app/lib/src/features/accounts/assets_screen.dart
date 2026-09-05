import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../home/home_screen.dart' show AddAccountDialog;
import '../transactions/transactions_providers.dart';
import 'account_detail_screen.dart';
import 'accounts_providers.dart';

/// 资产页（P4）：净资产卡（含总资产/总负债）→ 净值趋势/资产构成 就地切换图表 → 按类型分组账户卡片。
class AssetsScreen extends ConsumerStatefulWidget {
  const AssetsScreen({super.key});

  @override
  ConsumerState<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends ConsumerState<AssetsScreen> {
  bool _showNetWorth = true;

  static const _typeOrder = [
    ('cash', '现金'),
    ('savings', '银行卡'),
    ('credit', '信用卡'),
    ('wechat', '微信'),
    ('alipay', '支付宝'),
    ('other', '其他'),
  ];

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final active = accounts.where((a) => a.active).toList();
    var assets = 0;
    var debts = 0;
    for (final a in active) {
      if (a.type == 'credit') {
        debts += a.balance.abs();
      } else {
        assets += a.balance;
      }
    }
    final net = assets - debts;

    return Scaffold(
      appBar: AppBar(title: const Text('资产')),
      body: accounts.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('还没有账户'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AddAccountDialog(),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('新建账户'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                // 净资产卡（含总资产/总负债两栏；无调账按钮）
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('净资产', style: TextStyle(fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        formatFen(net),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: net < 0 ? Colors.red : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('总资产',
                                    style: TextStyle(fontSize: 11)),
                                Text(
                                  formatFen(assets),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.teal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            color: Theme.of(context)
                                .colorScheme
                                .outlineVariant,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('总负债',
                                    style: TextStyle(fontSize: 11)),
                                Text(
                                  formatFen(debts),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.red,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 图表切换按钮（就地切换，不跳二级页）
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('净值趋势')),
                    ButtonSegment(value: false, label: Text('资产构成')),
                  ],
                  selected: {_showNetWorth},
                  onSelectionChanged: (s) =>
                      setState(() => _showNetWorth = s.first),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: _showNetWorth
                        ? SizedBox(
                            key: const ValueKey('net'),
                            height: 220,
                            child: _netWorthChart(context),
                          )
                        : SizedBox(
                            key: const ValueKey('comp'),
                            height: 220,
                            child: _compositionChart(context),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                // 按类型分组账户卡片
                for (final (type, typeName) in _typeOrder)
                  if (accounts.any((a) => a.type == type)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                      child: Text(
                        typeName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final a in accounts.where((a) => a.type == type))
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Text(a.icon,
                              style: const TextStyle(fontSize: 22)),
                          title: Text(
                            a.name + (a.active ? '' : '（停用）'),
                            style: a.active
                                ? null
                                : const TextStyle(color: Colors.grey),
                          ),
                          trailing: Text(
                            (a.balance < 0 ? '-' : '') +
                                formatFen(a.balance.abs()),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: a.balance < 0
                                  ? Colors.red
                                  : Colors.teal,
                            ),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AccountDetailScreen(
                                  accountId: a.id),
                            ),
                          ),
                        ),
                      ),
                  ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AddAccountDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('新建账户'),
                ),
              ],
            ),
    );
  }

  /// 净值趋势图（近 12 月净流入累计折线，就地嵌入）。
  Widget _netWorthChart(BuildContext context) {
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
        if (t.datetime.year != m.year || t.datetime.month != m.month) {
          continue;
        }
        if (t.type == 'income' || t.type == 'transfer_in') {
          diff += t.amount / 100;
        } else if (t.type == 'expense' || t.type == 'transfer_out') {
          diff -= t.amount / 100;
        }
      }
      acc += diff;
      values.add(acc);
    }
    final maxV =
        values.fold<double>(0, (a, b) => b.abs() > a ? b.abs() : a);
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: (values.length - 1).toDouble(),
        minY: -maxV * 1.15,
        maxY: maxV * 1.15,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              interval: 2,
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
                show: true, color: Colors.teal.withValues(alpha: 0.1)),
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }

  /// 资产构成环形图（六类型活跃余额占比，就地嵌入）。
  Widget _compositionChart(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    const order = [
      ('cash', '现金', Color(0xFF4CAF50)),
      ('savings', '银行卡', Color(0xFF2196F3)),
      ('credit', '信用卡', Color(0xFFF44336)),
      ('wechat', '微信', Color(0xFF9CCC65)),
      ('alipay', '支付宝', Color(0xFF00BCD4)),
      ('other', '其他', Color(0xFF9E9E9E)),
    ];
    final sums = <String, double>{};
    for (final a in accounts) {
      if (!a.active) continue;
      sums[a.type] = (sums[a.type] ?? 0) + a.balance / 100;
    }
    final sections = <PieChartSectionData>[];
    final grandTotal =
        sums.values.fold<double>(0, (a, b) => a + b.abs());
    for (final (type, name, color) in order) {
      final v = sums[type] ?? 0;
      if (v != 0) {
        final share = grandTotal <= 0 ? 0.0 : (v.abs() / grandTotal);
        sections.add(PieChartSectionData(
          value: v.abs(),
          color: color,
          radius: 48,
          titlePositionPercentageOffset: 1.2,
          title: share < 0.04 ? '' : name,
          titleStyle: const TextStyle(
            fontSize: 9,
            color: Colors.black87,
            fontWeight: FontWeight.w500,
          ),
        ));
      }
    }
    return sections.isEmpty
        ? const Center(child: Text('暂无数据'))
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 180,
                  child: PieChart(
                    PieChartData(
                      sections: sections,
                      centerSpaceRadius: 40,
                      sectionsSpace: 2,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                for (final (type, name, color) in order)
                  if ((sums[type] ?? 0) != 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration:
                                BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Text(name,
                              style: Theme.of(context).textTheme.bodyMedium),
                          const Spacer(),
                          Text(
                            formatFen(((sums[type] ?? 0) * 100).round()),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          );
  }
}