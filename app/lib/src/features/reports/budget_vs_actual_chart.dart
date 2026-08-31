import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/budgets/budgets_controller.dart';
import 'package:bookkeeping_app/src/features/budgets/budgets_providers.dart';
import 'package:bookkeeping_app/src/shared/report_cache.dart';

/// 单条预算的实际支出数据。
class BudgetVsActualItem {
  const BudgetVsActualItem({required this.budget, required this.spent});

  final BudgetBrief budget;

  /// 当前周期内实际支出（分）。
  final int spent;
}

/// 预算 vs 实际纯数据（可测试）：
/// 仅针对当前账本的 month 周期预算，逐条计算 spentThisPeriod（复用 M3.1）。
class BudgetVsActualData {
  const BudgetVsActualData({required this.items});

  final List<BudgetVsActualItem> items;

  /// 是否配置了月度预算（空态标志：未配置时 true）。
  bool get isEmpty => items.isEmpty;

  /// 汇总某账本 [journalId] 的 month 周期预算及其实付款。
  static Future<BudgetVsActualData> compute(
    AppDatabase db, {
    required int journalId,
    required List<BudgetBrief> budgets,
  }) async {
    final monthBudgets = budgets
        .where((b) => b.journalId == journalId && b.period == BudgetPeriod.month)
        .toList();
    final items = <BudgetVsActualItem>[];
    for (final budget in monthBudgets) {
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: budget.journalId,
        categoryId: budget.categoryId,
        period: budget.period,
        periodStart: budget.periodStart,
      );
      items.add(BudgetVsActualItem(budget: budget, spent: spent));
    }
    return BudgetVsActualData(items: items);
  }
}

/// 预算 vs 实际对比柱状图（M2.5）：当前账本 month 周期预算，
/// 每条预算一组双柱（预算额度灰柱 vs 实际支出彩色柱），
/// 实际柱颜色按状态：超过红 / ≥80% 橙 / 正常蓝；未配置预算时显示引导空态。
class BudgetVsActualChart extends ConsumerStatefulWidget {
  const BudgetVsActualChart({super.key, required this.journalId});

  /// 当前账本（null 表示未选择，显示提示）。
  final int? journalId;

  @override
  ConsumerState<BudgetVsActualChart> createState() => _BudgetVsActualChartState();
}

class _BudgetVsActualChartState extends ConsumerState<BudgetVsActualChart> {
  bool _budgetsLoaded = false;

  void _ensureBudgetsLoaded() {
    if (_budgetsLoaded) return;
    _budgetsLoaded = true;
    Future(() async {
      await ref.read(budgetsControllerProvider.notifier).load();
    });
  }

  Color _actualColor(int spent, int amount) => switch (
        BudgetsController.statusOf(spent, amount)) {
      BudgetStatus.exceeded => Colors.red,
      BudgetStatus.warning => Colors.orange,
      BudgetStatus.healthy => Colors.blue,
    };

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
    _ensureBudgetsLoaded();
    final budgets = ref.watch(budgetsControllerProvider);
    if (budgets.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('预算 vs 实际', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 24),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    Text('暂无预算', style: Theme.of(context).textTheme.bodyLarge),
                    const SizedBox(height: 4),
                    Text(
                      '前往设置（后续 M3.1 界面完善）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('预算 vs 实际', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            FutureBuilder<BudgetVsActualData>(
              future: cachedReportAggregate(
                reportCacheKey('budgetVsActual-${budgets.length}', journalId),
                () => BudgetVsActualData.compute(
                  ref.read(databaseProvider),
                  journalId: journalId,
                  budgets: budgets,
                ),
              ),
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
                if (data.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('暂无预算，前往设置（后续 M3.1 界面完善）')),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 240, child: _chart(context, data)),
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

  /// 分组柱状图：每条预算一组双柱（预算灰柱 + 实际状态色柱），Y=金额（元）。
  Widget _chart(BuildContext context, BudgetVsActualData data) {
    final items = data.items;
    var maxValue = 0;
    for (final item in items) {
      if (item.spent > maxValue) maxValue = item.spent;
      if (item.budget.amount > maxValue) maxValue = item.budget.amount;
    }
    final maxY = (maxValue / 100) * 1.2;
    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxY > 0 ? maxY : 1,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (var i = 0; i < items.length; i++)
            BarChartGroupData(
              x: i * 2,
              barRods: [
                BarChartRodData(
                  toY: items[i].budget.amount / 100,
                  color: Colors.grey.shade500,
                  width: 10,
                ),
                BarChartRodData(
                  toY: items[i].spent / 100,
                  color: _actualColor(items[i].spent, items[i].budget.amount),
                  width: 10,
                ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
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
              interval: 2,
              getTitlesWidget: (value, meta) {
                final index = value.round() ~/ 2;
                if (index < 0 || index >= items.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _shortLabel(items[index].budget.categoryName),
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

  /// 过长分类名截断，避免 X 轴标签溢出。
  String _shortLabel(String name) {
    if (name.length <= 4) return name;
    return '${name.substring(0, 4)}…';
  }

  /// 图例：预算（灰）/ 实际（蓝，超支红、80%橙）。
  Widget _legend(BuildContext context) {
    return Row(
      children: [
        _legendDot(Colors.grey.shade500),
        const SizedBox(width: 4),
        Text('预算', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 16),
        _legendDot(Colors.blue),
        const SizedBox(width: 4),
        Text('实际', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 16),
        _legendDot(Colors.orange),
        const SizedBox(width: 4),
        Text('≥80%', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 16),
        _legendDot(Colors.red),
        const SizedBox(width: 4),
        Text('超支', style: Theme.of(context).textTheme.bodySmall),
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