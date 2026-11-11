import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../../shared/data_revision.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_children_aggregator.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/persistent_bar_chart.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../data/database_provider.dart';
import '../../shared/tx_query_service.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_controller.dart';
import 'category_transactions_screen.dart';

/// 三十六期 F6：一级分类点开后的「二级分类总览」。
///
/// 结构对齐洞察页：顶部合计 + 环比、二级分类环比双柱图、逐项卡片（金额/环比/占比），
/// 点某个二级分类再进流水明细。
class CategoryChildrenScreen extends ConsumerWidget {
  const CategoryChildrenScreen({
    super.key,
    required this.topCategoryId,
    required this.name,
    required this.icon,
    required this.type,
    required this.start,
    required this.end,
  });

  final int topCategoryId;
  final String name;
  final String icon;

  /// `expense` / `income`。
  final String type;
  final DateTime start;
  final DateTime end;

  /// 三十七期 F2：只查本页需要的区间（上期起点 ~ 本期终点），不再读全量内存 state。
  Future<List<TransactionBrief>> _loadTxs(WidgetRef ref) {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return Future.value(const <TransactionBrief>[]);
    final isWholeMonth = start.day == 1 &&
        end.day == 1 &&
        start.month + 1 == end.month &&
        start.year == end.year;
    final prevStart = isWholeMonth
        ? DateTime(start.year, start.month - 1, 1)
        : start.subtract(end.difference(start));
    return TxQueryService.query(
      ref.read(databaseProvider),
      journalId: journalId,
      start: prevStart,
      end: end,
      endInclusive: true,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 四十期 F1：数据变更后重建（future 在 build 内创建 → 顺带重查）
    ref.watch(dataRevisionProvider);
    return FutureBuilder<List<TransactionBrief>>(
      future: _loadTxs(ref),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(title: Text(name)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        return _body(context, ref, snapshot.data ?? const <TransactionBrief>[]);
      },
    );
  }

  Widget _body(
      BuildContext context, WidgetRef ref, List<TransactionBrief> txs) {
    final nodes = ref.watch(categoriesControllerProvider);

    final parentOf = <int, int?>{};
    final names = <int, String>{};
    final iconOf = <int, String>{};
    void walk(List<CategoryNode> list) {
      for (final n in list) {
        parentOf[n.category.id] = n.category.parentId;
        names[n.category.id] = n.category.name;
        iconOf[n.category.id] = n.category.icon;
        walk(n.children);
      }
    }

    walk(nodes);

    // 上一期：整月区间对齐到上一个自然月，其它区间取紧邻的等长窗口
    // （与洞察页"本月 vs 上月"口径一致，避免出现 8/31~9/30 这种错位）
    final isWholeMonth = start.day == 1 &&
        end.day == 1 &&
        start.month + 1 == end.month &&
        start.year == end.year;
    final DateTime prevStart;
    final DateTime prevEnd;
    if (isWholeMonth) {
      prevStart = DateTime(start.year, start.month - 1, 1);
      prevEnd = start;
    } else {
      final span = end.difference(start);
      prevEnd = start;
      prevStart = start.subtract(span);
    }

    final rows = CategoryChildrenAggregator.sumByChild(
      txs: txs,
      topCategoryId: topCategoryId,
      parentOf: parentOf,
      names: names,
      start: start,
      end: end,
      prevStart: prevStart,
      prevEnd: prevEnd,
      type: type,
    );

    final currentTotal = rows.fold<int>(0, (s, r) => s + r.current);
    final prevTotal = rows.fold<int>(0, (s, r) => s + r.previous);
    final ratio = prevTotal == 0
        ? (currentTotal == 0 ? 0.0 : null)
        : (currentTotal - prevTotal) / prevTotal;
    final fmt = DateFormat('M/d');

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          16 + AppTokens.navFloatingInset,
        ),
        children: [
          SectionCard(
            title: '本期合计',
            subtitle: '${fmt.format(start)} ~ ${fmt.format(end.subtract(const Duration(days: 1)))}'
                ' · 上期 ${fmt.format(prevStart)} ~ ${fmt.format(prevEnd.subtract(const Duration(days: 1)))}',
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatFen(currentTotal),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '上期 ${formatFen(prevTotal)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTokens.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                _ChangeBadge(ratio: ratio),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const SectionCard(
              child: EmptyState(
                compact: true,
                icon: Icons.donut_small_outlined,
                title: '该分类暂无子分类与流水',
              ),
            )
          else ...[
            SectionCard(
              title: '二级分类环比（本期 vs 上期）',
              subtitle: '点一下柱子可常显数值',
              child: SizedBox(
                height: 200,
                child: PersistentBarChart(
                  data: BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: _maxY(rows),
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
                          reservedSize: 34,
                          getTitlesWidget: (value, meta) {
                            final i = value.toInt();
                            if (i < 0 || i >= rows.length) {
                              return const SizedBox.shrink();
                            }
                            final label = rows[i].name;
                            return SideTitleWidget(
                              meta: meta,
                              child: Text(
                                label.length > 5
                                    ? '${label.substring(0, 5)}…'
                                    : label,
                                style: const TextStyle(fontSize: 9),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                            BarTooltipItem(
                          '${rows[groupIndex].name}\n'
                          '${rodIndex == 0 ? '本期' : '上期'} ${formatFen((rod.toY * 100).round())}',
                          TextStyle(
                            color: rodIndex == 0
                                ? AppTokens.expenseColor
                                : AppTokens.textTertiary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < rows.length; i++)
                        BarChartGroupData(
                          x: i,
                          barsSpace: 3,
                          barRods: [
                            BarChartRodData(
                              toY: rows[i].current / 100,
                              width: 9,
                              color: AppTokens.expenseColor,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            BarChartRodData(
                              toY: rows[i].previous / 100,
                              width: 9,
                              color: AppTokens.textTertiary.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: '二级分类明细',
              subtitle: '点击查看该子分类的流水',
              child: Column(
                children: [
                  for (final r in rows) ...[
                    SoftListTile(
                      title: r.name,
                      subtitle:
                          '本期 ${formatFen(r.current)} · 上期 ${formatFen(r.previous)}',
                      leading: StoredIcon(
                        r.childId == null ? null : iconOf[r.childId],
                        size: 22,
                        fallback: AppIcons.fallbackCategory,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ChangeBadge(ratio: r.changeRatio),
                          const SizedBox(width: 6),
                          Text(
                            '${r.count} 笔',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTokens.textTertiary,
                            ),
                          ),
                        ],
                      ),
                      showChevron: true,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CategoryTransactionsScreen(
                              title: r.name,
                              categoryIds: r.childId == null
                                  ? {topCategoryId}
                                  : _ids(r.childId!, parentOf),
                              start: start,
                              end: end,
                              type: type,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Set<int> _ids(int root, Map<int, int?> parentOf) {
    final childrenOf = <int, List<int>>{};
    for (final e in parentOf.entries) {
      if (e.value == null) continue;
      childrenOf.putIfAbsent(e.value!, () => <int>[]).add(e.key);
    }
    final out = <int>{};
    final stack = <int>[root];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!out.add(id)) continue;
      final kids = childrenOf[id];
      if (kids != null) stack.addAll(kids);
    }
    return out;
  }

  static double _maxY(List<CategoryChildSummary> rows) {
    var maxV = 0;
    for (final r in rows) {
      if (r.current > maxV) maxV = r.current;
      if (r.previous > maxV) maxV = r.previous;
    }
    return maxV == 0 ? 1 : maxV / 100 * 1.15;
  }
}

/// 环比徽标：上升红（支出）/ 下降绿；上一期为 0 显示「新增」。
class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({required this.ratio});

  final double? ratio;

  @override
  Widget build(BuildContext context) {
    final up = (ratio ?? 0) > 0;
    final color = ratio == null
        ? AppTokens.textTertiary
        : (up ? const Color(0xFFC0654F) : const Color(0xFF3E9C6D));
    final text = ratio == null
        ? '新增'
        : '${up ? '↑' : (ratio == 0 ? '—' : '↓')}${(ratio!.abs() * 100).toStringAsFixed(0)}%';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
