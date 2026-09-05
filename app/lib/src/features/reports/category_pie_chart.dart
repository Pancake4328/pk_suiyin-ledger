import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/category_aggregator.dart';
import '../../shared/labeled_pie_chart.dart';
import '../../shared/report_cache.dart';

/// 分类占比饼图：按分类 SUM 支出/收入画饼图，可切换支出/收入，展示图例与占比总和。
class CategoryPieChart extends ConsumerStatefulWidget {
  const CategoryPieChart({
    super.key,
    required this.journalId,
    required this.month,
    this.start,
    this.end,
  });

  final int? journalId;
  final DateTime month;

  /// 可选区间（洞察周/年/自定义）；为空时按 month 推导当月。
  final DateTime? start;
  final DateTime? end;

  @override
  ConsumerState<CategoryPieChart> createState() => _CategoryPieChartState();
}

class _CategoryPieChartState extends ConsumerState<CategoryPieChart> {
  static const _palette = [
    Color(0xFFF44336),
    Color(0xFFFF9800),
    Color(0xFFFFC107),
    Color(0xFF4CAF50),
    Color(0xFF2196F3),
    Color(0xFF3F51B5),
    Color(0xFF9C27B0),
    Color(0xFF009688),
    Color(0xFF795548),
    Color(0xFF607D8B),
  ];

  String _type = 'expense';

  (DateTime, DateTime) get _range {
    final month = widget.month;
    final start = widget.start ?? DateTime(month.year, month.month, 1);
    final end = widget.end ??
        DateTime(month.year, month.month + 1, 1)
            .subtract(const Duration(microseconds: 1));
    return (start, end);
  }

  Future<List<({int categoryId, int amount, String name})>> _load() {
    final (start, end) = _range;
    final month = widget.month;
    return cachedReportAggregate(
      reportCacheKey('category-$_type', widget.journalId!,
          year: month.year, month: month.month),
      () => CategoryAggregator.sumWithNames(
        ref.read(databaseProvider),
        journalId: widget.journalId!,
        type: _type,
        start: start,
        end: end,
      ),
    );
  }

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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '分类占比饼图',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('支出')),
                ButtonSegment(value: 'income', label: Text('收入')),
              ],
              selected: {_type},
              onSelectionChanged: (selection) =>
                  setState(() => _type = selection.first),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<({int categoryId, int amount, String name})>>(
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
                final total = data.fold<int>(
                    0, (sum, item) => sum + item.amount);
                if (data.isEmpty) {
                  final label = _type == 'expense' ? '支出' : '收入';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('暂无$label数据')),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '占比总和 = ${_type == 'expense' ? '总支出' : '总收入'} ${formatFen(total)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    LabeledPieChart(
                      data: [
                        for (var i = 0; i < data.length; i++)
                          (
                            name: data[i].name,
                            value: data[i].amount.toDouble(),
                            color: _palette[i % _palette.length],
                          ),
                      ],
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