import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/labeled_pie_chart.dart';
import '../../shared/net_worth_aggregator.dart';
import '../../shared/time_range_selector.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import 'account_detail_screen.dart';
import 'account_form_screen.dart';
import 'accounts_controller.dart';
import 'accounts_providers.dart';

/// 资产页（P4）：净资产卡（含总资产/总负债）→ 净值趋势/资产构成 就地切换图表 → 按类型分组账户卡片。
class AssetsScreen extends ConsumerStatefulWidget {
  const AssetsScreen({super.key});

  @override
  ConsumerState<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends ConsumerState<AssetsScreen> {
  bool _showNetWorth = true;

  // 内嵌净值趋势图的日期范围（默认「本月」，与账户详情/独立净值趋势页一致）。
  DateRange _range = resolveRange(RangePreset.month, DateTime.now());

  static const _typeOrder = [
    ('cash', '现金'),
    ('savings', '银行卡'),
    ('credit', '信用卡'),
    ('wechat', '微信'),
    ('alipay', '支付宝'),
    ('other', '其他'),
  ];

  /// 跳转统一账户表单页；返回 true 时刷新账户列表。
  Future<void> _openAccountForm() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AccountFormScreen()),
    );
    if (created == true) {
      await ref.read(accountsControllerProvider.notifier).load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final active = accounts.where((a) => a.active).toList();
    final bd = NetWorthAggregator.breakdown(
        [for (final a in active) _accountOf(a)]);
    final assets = bd.assets;
    final debts = bd.debts;
    final net = bd.net;

    return Scaffold(
      appBar: AppBar(title: const Text('资产')),
      body: accounts.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: '还没有账户',
                action: SoftButton(
                  label: '新建账户',
                  icon: Icons.add,
                  variant: SoftButtonVariant.primary,
                  onPressed: _openAccountForm,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gapPage,
                12,
                AppTokens.gapPage,
                12 + AppTokens.navFloatingInset,
              ),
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
                      MetricGrid(
                        columns: 2,
                        centered: true,
                        showDots: false,
                        items: [
                          MetricItem(
                            label: '总资产',
                            value: formatFen(assets),
                            valueColor: Colors.teal,
                          ),
                          MetricItem(
                            label: '总负债',
                            value: formatFen(debts),
                            valueColor: Colors.red,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 图表切换按钮（就地切换，不跳二级页）
                PillTabs(
                  items: const ['净值趋势', '资产构成'],
                  selectedIndex: _showNetWorth ? 0 : 1,
                  onChanged: (i) => setState(() => _showNetWorth = i == 0),
                ),
                // 日期范围选择：仅在「净值趋势」档显示（资产构成无时间维度）。
                if (_showNetWorth) ...[
                  const SizedBox(height: 4),
                  RangePresetSelector(
                    range: _range,
                    onChanged: (r) => setState(() => _range = r),
                  ),
                ],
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
                        : KeyedSubtree(
                            // 资产构成：高度随账户类型数自适应（图 + 图例行数），不再固定 220
                            key: const ValueKey('comp'),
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
                    SoftGroupCard(
                      children: [
                        for (final a in accounts.where((a) => a.type == type))
                          _buildAccountRow(context, a),
                      ],
                    ),
                  ],
                const SizedBox(height: 16),
                SoftButton(
                  label: '新建账户',
                  icon: Icons.add,
                  variant: SoftButtonVariant.primary,
                  expand: true,
                  onPressed: _openAccountForm,
                ),
              ],
            ),
    );
  }

  /// 资产页账户条目（三十期 F9 / I11，D10=A + D11=A）：
  /// - **纵向加高**（条目上下留白 11 → **20**；因 `SoftListTile` 的
  ///   `minHeight: 56` 会把较小的上下留白吞掉，实测 16 仍是 56、20 才到 62），
  ///   横向内边距保持 16 不动；
  /// - 有卡面横条 [AccountBrief.cardFaceStrip] 时作**行背景**并叠可读遮罩
  ///   （口径与「记一笔」账户选择弹层一致）；无卡面保持默认底色。
  Widget _buildAccountRow(BuildContext context, AccountBrief a) {
    final strip = a.cardFaceStrip;
    final hasStrip = strip != null;
    return Stack(
      children: [
        if (hasStrip)
          Positioned.fill(
            child: Image.memory(
              strip,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        if (hasStrip)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                // 可读性遮罩：与账户选择弹层同口径（浅色蒙层）。
                color: AppTokens.surface.withValues(alpha: 0.72),
              ),
            ),
          ),
        SoftListTile(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          leading: StoredIcon(
            a.icon,
            size: 22,
            fallback: AppIcons.fallbackAccount,
          ),
          title: a.name + (a.active ? '' : '（停用）'),
          trailingText:
              (a.balance < 0 ? '-' : '') + formatFen(a.balance.abs()),
          trailingTextColor: a.balance < 0 ? Colors.red : Colors.teal,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AccountDetailScreen(accountId: a.id),
            ),
          ),
        ),
      ],
    );
  }

  /// 净值趋势图（按 [_range] 范围的真实净资产折线，就地嵌入）。
  ///
  /// 数据源与独立「净值趋势」页共用 NetWorthAggregator（口径：某时点净资产 =
  /// 全部账户余额之和），并按跨度决定按天/按月取点。因此曲线最新点恒等于净资产卡
  /// 显示的净值。
  Widget _netWorthChart(BuildContext context) {
    final accountBriefs = ref.watch(accountsControllerProvider);
    final txBriefs = ref.watch(transactionsControllerProvider);
    final now = DateTime.now();
    final spanDays = _range.end.difference(_range.start).inDays;
    final monthly = _range.preset == RangePreset.year ||
        spanDays > NetWorthAggregator.monthlyThresholdDays;
    final series = NetWorthAggregator.rangeSeries(
      accounts: [for (final a in accountBriefs) _accountOf(a)],
      txs: [for (final t in txBriefs) _txOf(t)],
      start: _range.start,
      end: _range.end,
      now: now,
      monthly: monthly,
    );
    if (series.isEmpty) {
      return const EmptyState(
        compact: true,
        icon: Icons.show_chart,
        title: '暂无数据',
      );
    }
    final labels = [
      for (final p in series)
        monthly ? DateFormat('MM月').format(p.at) : DateFormat('M/d').format(p.at),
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
    return LineChart(
      LineChartData(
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
    final data = <({String name, double value, Color color})>[
      for (final (type, name, color) in order)
        if ((sums[type] ?? 0) != 0)
          (name: name, value: (sums[type] ?? 0).abs(), color: color),
    ];
    if (data.isEmpty) {
      return const EmptyState(
        compact: true,
        icon: Icons.donut_small_outlined,
        title: '暂无数据',
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LabeledPieChart(data: data, height: 190),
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