import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/net_worth_aggregator.dart';
import '../../shared/time_range_selector.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/persistent_line_chart.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/tx_list_tile.dart';
import 'account_balance_card.dart';
import '../transactions/tx_detail_screen.dart';
import '../transactions/quick_entry_screen.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/transactions_controller.dart' show TransactionBrief;
import '../categories/categories_controller.dart' show CategoryNode;
import '../categories/categories_providers.dart';
import 'account_form_screen.dart';
import '../journals/journals_providers.dart';
import 'accounts_providers.dart';
import 'account_tx_sort.dart';
import '../../shared/day_group_header.dart';

/// 账户二级页（T3）：余额大卡 → 收支折线（支出/收入切换）→ 本账户流水 → 底部横排 编辑/停用/删除。
class AccountDetailScreen extends ConsumerStatefulWidget {
  const AccountDetailScreen({super.key, required this.accountId});

  final int accountId;

  @override
  ConsumerState<AccountDetailScreen> createState() =>
      _AccountDetailScreenState();
}

class _AccountDetailScreenState extends ConsumerState<AccountDetailScreen> {
  bool _showIncome = false;

  // 默认「本月」。
  DateRange _range = resolveRange(RangePreset.month, DateTime.now());

  /// 当前方向（收入/支出）下该条流水计入的金额（分）。
  int _amountOf(TransactionBrief t) {
    if (_showIncome) {
      return (t.type == 'income' || t.type == 'transfer_in') ? t.amount : 0;
    }
    return (t.type == 'expense' || t.type == 'transfer_out') ? t.amount : 0;
  }

  /// 分类名映射（两级树 flatten）。
  String? _categoryNameOf(int? categoryId) {
    if (categoryId == null) return null;
    final nodes = ref.watch(categoriesControllerProvider);
    final pathNames = buildCategoryPathNames(nodes);
    final pathName = pathNames[categoryId];
    if (pathName != null) return pathName;
    for (final node in nodes) {
      final hit = _flattenCat(node)
          .where((c) => c.category.id == categoryId)
          .firstOrNull;
      if (hit != null) return hit.category.name;
    }
    return null;
  }

  List<CategoryNode> _flattenCat(CategoryNode node) => [
    node,
    ...node.children.expand((c) => _flattenCat(c)),
  ];

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final controller = ref.read(accountsControllerProvider.notifier);
    final account = accounts.where((a) => a.id == widget.accountId).firstOrNull;
    if (account == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('账户')),
        body: const Center(
          child: EmptyState(
            icon: Icons.account_circle_outlined,
            title: '账户不存在',
          ),
        ),
      );
    }
    // 三十七期 F2：本账户流水按需查库（全历史 + 本账户过滤）。
    final journalId =
        ref.watch(journalsControllerProvider.notifier).currentJournalId;
    final txs = journalId == null
        ? const <TransactionBrief>[]
        : (ref.watch(fullHistoryTransactionsProvider(journalId)).valueOrNull ??
            const <TransactionBrief>[]);
    final accountTxs = sortAccountTransactions(
      txs.where((t) => t.accountId == widget.accountId).toList(),
    );
    // 按天分组（流水已按时间倒序，分组顺序天然为最新在前）
    final byDay = <String, List<TransactionBrief>>{};
    for (final t in accountTxs) {
      byDay
          .putIfAbsent(DateFormat('yyyy-MM-dd').format(t.datetime), () => [])
          .add(t);
    }

    // 收支聚合：按当前范围取点（跨度 ≤ 62 天按天，年/更长跨度按月）。
    final spanDays = _range.end.difference(_range.start).inDays;
    final byMonth =
        _range.preset == RangePreset.year ||
        spanDays > NetWorthAggregator.monthlyThresholdDays;
    final monthly = <double>[];
    final labels = <String>[];
    // 三十七期 F4：先一次性把流水按桶汇总（O(n)），再按桶取值，
    // 避免"每个点扫一遍全部流水"（O(点数 × n)，年跨度时是百万级循环）。
    if (byMonth) {
      final sums = <String, double>{};
      for (final t in accountTxs) {
        final key = '${t.datetime.year}-${t.datetime.month}';
        sums[key] = (sums[key] ?? 0) + _amountOf(t) / 100;
      }
      var m = DateTime(_range.start.year, _range.start.month);
      final lastMonth = DateTime(_range.end.year, _range.end.month);
      while (!m.isAfter(lastMonth)) {
        monthly.add(sums['${m.year}-${m.month}'] ?? 0);
        labels.add(DateFormat('MM月').format(m));
        m = DateTime(m.year, m.month + 1);
      }
    } else {
      final sums = <String, double>{};
      for (final t in accountTxs) {
        final key =
            '${t.datetime.year}-${t.datetime.month}-${t.datetime.day}';
        sums[key] = (sums[key] ?? 0) + _amountOf(t) / 100;
      }
      var d = DateTime(_range.start.year, _range.start.month, _range.start.day);
      final lastDay = DateTime(
        _range.end.year,
        _range.end.month,
        _range.end.day,
      );
      while (!d.isAfter(lastDay)) {
        monthly.add(sums['${d.year}-${d.month}-${d.day}'] ?? 0);
        labels.add(DateFormat('M/d').format(d));
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    final maxV = monthly.fold<double>(0, (a, b) => b > a ? b : a);
    final labelInterval = monthly.length <= 10
        ? 1
        : (monthly.length / 6).ceil();

    return Scaffold(
      appBar: AppBar(title: Text(account.name)),
      body: Column(
        children: [
          // 二十九期 F4（I3/D7）：卡面 + 范围/切换 + 折线 + 流水纳入同一滚动域，
          // 底部「编辑/调账/删除」保持固定（既有交互不退化）。
          Expanded(
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 余额大卡（卡面统一比例，二十八期 F2）
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.gapPage,
                          12,
                          AppTokens.gapPage,
                          12,
                        ),
                        child: AccountBalanceCard(account: account),
                      ),
                      // 收支折线（切换）+ 右侧周期下拉
                      // （二十九期 F5 / D5：原「本月支出」文案位置换成周/月/年/自定义下拉）
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.gapPage,
                        ),
                        // 三十期 F6 / I2：档位按钮与周期下拉**纵向等高**。
                        // 以左侧 PillTabs 的自然高度为基准，用 IntrinsicHeight +
                        // CrossAxisAlignment.stretch 把右侧下拉补足到同高；
                        // 不改 PillTabs 自身实现，其它页面不受影响。
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: PillTabs(
                                  items: const ['支出', '收入'],
                                  selectedIndex: _showIncome ? 1 : 0,
                                  onChanged: (i) =>
                                      setState(() => _showIncome = i == 1),
                                ),
                              ),
                              const SizedBox(width: 12),
                              RangePresetDropdown(
                                range: _range,
                                onChanged: (r) => setState(() => _range = r),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 160,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.gapPage,
                          ),
                          child: PersistentLineChart(
                            data: LineChartData(
                              minX: 0,
                              maxX: (monthly.length - 1).toDouble(),
                              minY: 0,
                              maxY: maxV > 0 ? maxV * 1.2 : 1,
                              gridData: const FlGridData(
                                drawVerticalLine: false,
                              ),
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                leftTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 28,
                                    interval: labelInterval.toDouble(),
                                    getTitlesWidget: (value, meta) {
                                      final i = value.round();
                                      if (i < 0 || i >= monthly.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return SideTitleWidget(
                                        meta: meta,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            labels[i],
                                            style: const TextStyle(fontSize: 9),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              // 三十六期 F5：点选常显（松手仍显示数值）
                              lineTouchData: LineTouchData(
                                touchTooltipData: LineTouchTooltipData(
                                  getTooltipItems: (spots) => [
                                    for (final s in spots)
                                      LineTooltipItem(
                                        '${labels.isEmpty ? '' : labels[s.spotIndex.clamp(0, labels.length - 1)]} '
                                        '${_showIncome ? '收入' : '支出'} ${formatFen((s.y * 100).round())}',
                                        TextStyle(
                                          color: _showIncome
                                              ? Colors.green
                                              : Colors.blue,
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
                                    for (var i = 0; i < monthly.length; i++)
                                      FlSpot(i.toDouble(), monthly[i]),
                                  ],
                                  color: _showIncome
                                      ? Colors.green
                                      : Colors.blue,
                                  barWidth: 2,
                                  isCurved: false,
                                  dotData: const FlDotData(show: false),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                    ],
                  ),
                ),
                // 本账户流水（随卡面/图表一起滚动）
                if (accountTxs.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: '本账户暂无流水',
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.gapPage,
                      4,
                      AppTokens.gapPage,
                      16,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        for (final day in byDay.keys) ...[
                          DayGroupHeader(
                            day: day,
                            totalText: _txDayTotal(byDay[day]!),
                          ),
                          // 三十二期 F1：间隔由日头条自身承担（去掉卡片下边距，
                          // 使日期/金额在两卡之间居中）。
                          SoftGroupCard(
                            margin: EdgeInsets.zero,
                            children: [
                              for (final t in byDay[day]!)
                                TxListTile(
                                  timeText: DateFormat('HH:mm')
                                      .format(t.datetime),
                                  leading: Icon(
                                    _txIcon(t.type),
                                    size: 18,
                                    color: AppTokens.colorForTxType(
                                      t.type,
                                      amountSign: t.amount.sign,
                                    ),
                                  ),
                                  note: '',
                                  fallbackTitle:
                                      (t.type == 'transfer_out' ||
                                          t.type == 'transfer_in')
                                      ? '转账'
                                      : (_categoryNameOf(t.categoryId) ??
                                            (t.note.isNotEmpty ? t.note : '')),
                                  trailing: TxTrailingAmount(
                                    amountText:
                                        _txSign(t.type) + formatFen(t.amount),
                                    subText: t.balanceAfter == null
                                        ? '余额待重算'
                                        : '余额 ${formatFen(t.balanceAfter!)}',
                                    amountColor: AppTokens.colorForTxType(
                                      t.type,
                                      amountSign: t.amount.sign,
                                    ),
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => TxDetailScreen(brief: t),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          // 底部横排：编辑 / 停用 / 删除
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gapPage,
              12,
              AppTokens.gapPage,
              12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: SoftButton(
                    label: '编辑',
                    icon: Icons.edit,
                    variant: SoftButtonVariant.secondary,
                    expand: true,
                    onPressed: () => Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => AccountFormScreen(accountId: account.id),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SoftButton(
                    label: '调账',
                    icon: Icons.repeat,
                    variant: SoftButtonVariant.secondary,
                    expand: true,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const QuickEntryScreen(initialType: 'adjust'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SoftButton(
                    label: '删除',
                    icon: Icons.delete_outline,
                    variant: SoftButtonVariant.danger,
                    expand: true,
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('删除账户'),
                          content: const Text('有流水的账户无法删除。确定删除？'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(c).pop(false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(c).pop(true),
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true && context.mounted) {
                        try {
                          await controller.delete(account.id);
                          if (context.mounted) Navigator.of(context).pop();
                          if (context.mounted) {
                            showAppToast(context, '已删除');
                          }
                        } on StateError catch (e) {
                          if (context.mounted) {
                            showAppToast(context, e.message);
                          }
                        }
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 账户流水行图标 / 颜色 / 金额符号（十一期 R2：按天分组后的行渲染）。
IconData _txIcon(String type) => switch (type) {
  'income' => Icons.south_west,
  'transfer_in' || 'transfer_out' => Icons.swap_horiz,
  'adjust' => Icons.tune,
  _ => Icons.north_east,
};

String _txSign(String type) =>
    (type == 'expense' || type == 'transfer_out' || type == 'adjust')
    ? '-'
    : '+';

/// 当日合计（收入 - 支出，含正负号），与账单页日头口径一致。
String _txDayTotal(List<TransactionBrief> list) {
  var income = 0;
  var expense = 0;
  for (final t in list) {
    if (t.type == 'income' || t.type == 'transfer_in') {
      income += t.amount;
    } else if (t.type == 'expense' || t.type == 'transfer_out') {
      expense += t.amount;
    }
  }
  final v = income - expense;
  return '${v >= 0 ? '+' : '-'}${formatFen(v.abs())}';
}
