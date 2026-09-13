import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/category_top_aggregator.dart';
import 'category_transactions_screen.dart';

/// 洞察页「一级分类统计」卡片（十一期 R4）：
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('一级分类统计', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('支出')),
                ButtonSegment(value: 'income', label: Text('收入')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<CategoryTopSummary>>(
              future: _load(),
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
                  final label = _type == 'expense' ? '支出' : '收入';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('本区间暂无$label数据')),
                  );
                }
                final total = data.fold<int>(0, (s, e) => s + e.amount);
                return Column(
                  children: [
                    for (final e in data)
                      InkWell(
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
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(e.icon,
                                      style: const TextStyle(fontSize: 16)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      e.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    formatFen(e.amount),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                  const Icon(Icons.chevron_right,
                                      size: 18, color: Colors.grey),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: total == 0 ? 0 : e.amount / total,
                                  minHeight: 6,
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
