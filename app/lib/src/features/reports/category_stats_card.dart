import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/category_top_aggregator.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/section_card.dart';
import 'category_transactions_screen.dart';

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
              return Column(
                children: [
                  for (final e in data) ...[
                    _CategoryStatRow(
                      icon: e.icon,
                      name: e.name,
                      amount: e.amount,
                      ratio: total == 0 ? 0 : e.amount / total,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CategoryTransactionsScreen(
                            title: e.name,
                            categoryIds: e.categoryIds,
                            start: widget.start,
                            end: widget.end,
                            type: _type,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 一级分类占比行：图标 + 名称 + 金额 + 细进度条 + 占比小字。
class _CategoryStatRow extends StatelessWidget {
  const _CategoryStatRow({
    required this.icon,
    required this.name,
    required this.amount,
    required this.ratio,
    this.onTap,
  });

  final String icon;
  final String name;
  final int amount;
  final double ratio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = (ratio * 100);
    final percentText = percent >= 10
        ? '${percent.toStringAsFixed(1)}%'
        : '${percent.toStringAsFixed(2)}%';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StoredIcon(icon, size: 16, fallback: AppIcons.fallbackCategory),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                AmountText(formatFen(amount), size: AmountSize.body),
                const Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: Color(0xFF98A0AE),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 5,
                backgroundColor: const Color(0xFFEFF2F6),
                valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '占比 $percentText',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF98A0AE)),
            ),
          ],
        ),
      ),
    );
  }
}
