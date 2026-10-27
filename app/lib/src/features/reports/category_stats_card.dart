import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/category_top_aggregator.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/section_card.dart';
import 'category_children_screen.dart';

/// 洞察页「一级分类统计」卡片（十一期 R4；UI v3 改进度条行）：
/// 列出各一级分类（含其子分类）在区间内的支出/收入合计 + 占比条，
/// 点击进入该分类的流水二级页。金额为 0 的分类不显示。
class CategoryStatsCard extends ConsumerStatefulWidget {
  const CategoryStatsCard({
    super.key,
    required this.journalId,
    required this.start,
    required this.end,
  });

  final int? journalId;
  final DateTime start;
  final DateTime end;

  @override
  ConsumerState<CategoryStatsCard> createState() => _CategoryStatsCardState();
}

class _CategoryStatsCardState extends ConsumerState<CategoryStatsCard> {
  String _type = 'expense';

  Future<List<CategoryTopSummary>> _load() =>
      CategoryTopAggregator.sumByTopCategory(
        ref.read(databaseProvider),
        journalId: widget.journalId!,
        type: _type,
        start: widget.start,
        end: widget.end,
      );

  @override
  Widget build(BuildContext context) {
    final journalId = widget.journalId;
    if (journalId == null) return const SizedBox.shrink();
    return SectionCard(
      title: '一级分类统计',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PillTabs(
            items: const ['支出', '收入'],
            selectedIndex: _type == 'expense' ? 0 : 1,
            onChanged: (i) =>
                setState(() => _type = i == 0 ? 'expense' : 'income'),
          ),
          const SizedBox(height: 16),
          FutureBuilder<List<CategoryTopSummary>>(
            future: _load(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('加载失败：${snapshot.error}');
              }
              final data = snapshot.data;
              if (data == null) {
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
              if (data.isEmpty) {
                final label = _type == 'expense' ? '支出' : '收入';
                return EmptyState(
                  compact: true,
                  icon: Icons.donut_small_outlined,
                  title: '本区间暂无$label数据',
                );
              }
              final total = data.fold<int>(0, (s, e) => s + e.amount);
              return LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 10.0;
                  final cellWidth = (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final e in data)
                        _CompactCategoryCell(
                          width: cellWidth,
                          icon: e.icon,
                          name: e.name,
                          amount: e.amount,
                          ratio: total == 0 ? 0 : e.amount / total,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              // 三十六期 F6：一级分类点开 → 二级分类总览（环比卡 + 环比图）
                              builder: (_) => CategoryChildrenScreen(
                                topCategoryId: e.topCategoryId,
                                name: e.name,
                                icon: e.icon,
                                type: _type,
                                start: widget.start,
                                end: widget.end,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 一级分类紧凑单元（两列网格用）：图标 + 名称 + 金额 + 细占比条 + 占比小字
class _CompactCategoryCell extends StatelessWidget {
  const _CompactCategoryCell({
    required this.width,
    required this.icon,
    required this.name,
    required this.amount,
    required this.ratio,
    this.onTap,
  });

  final double width;
  final String icon;
  final String name;
  final int amount;
  final double ratio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = ratio * 100;
    final percentText = percent >= 10
        ? '${percent.toStringAsFixed(1)}%'
        : '${percent.toStringAsFixed(2)}%';
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: AppTokens.surfaceSunk,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StoredIcon(icon, size: 20, fallback: AppIcons.fallbackCategory),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatFen(amount),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTokens.textPrimary,
                    letterSpacing: -0.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  backgroundColor: AppTokens.surface,
                  valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                ),
              ),
              const SizedBox(height: 4),
              Text('占比 $percentText',
                  style: const TextStyle(
                      fontSize: 11, color: AppTokens.textTertiary)),
            ],
          ),
        ),
      ),
    );
  }
}
