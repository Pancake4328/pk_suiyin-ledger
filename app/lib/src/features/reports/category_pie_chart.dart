import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_top_aggregator.dart';
import '../../shared/labeled_pie_chart.dart';
import '../../shared/report_cache.dart';

/// 分类聚合结果行（分类 id / 金额（分）/ 名称）。
/// [CategoryTopAggregator.uncategorizedId] 行为「未分类」合成条目。
typedef CategoryPieRow = ({int categoryId, int amount, String name});

/// 饼图数据源：复用 [CategoryTopAggregator.sumByTopCategory] 归并到一级分类，
/// 并把无分类归属流水并入「未分类」（不静默丢弃）。供饼图与单测共用同一入口。
Future<List<CategoryPieRow>> loadCategoryPieRows(
  AppDatabase db, {
  required int journalId,
  required String type,
  required DateTime start,
  required DateTime end,
}) async {
  final tops = await CategoryTopAggregator.sumByTopCategory(
    db,
    journalId: journalId,
    type: type,
    start: start,
    end: end,
    includeUncategorized: true,
  );
  return <CategoryPieRow>[
    for (final t in tops)
      (categoryId: t.topCategoryId, amount: t.amount, name: t.name),
  ];
}

/// 分类占比饼图：按**一级分类**归并 SUM 支出/收入画饼图，可切换支出/收入，展示占比总和。
///
/// 口径与下方「一级分类统计」一致：复用 [CategoryTopAggregator.sumByTopCategory]，
/// 子 / 孙分类一律向上归入顶级祖先，扇区只出现一级分类。
///
/// UI v2：浅色柔和卡片 + 胶囊 Tab + 金额层级排版；**配色令牌与文案均保持不变**。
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
  String _type = 'expense';

  (DateTime, DateTime) get _range {
    final month = widget.month;
    final start = widget.start ?? DateTime(month.year, month.month, 1);
    final end = widget.end ??
        DateTime(month.year, month.month + 1, 1)
            .subtract(const Duration(microseconds: 1));
    return (start, end);
  }

  Future<List<CategoryPieRow>> _load() {
    final (start, end) = _range;
    return cachedReportAggregate(
      'category-$_type-${widget.journalId!}-${start.microsecondsSinceEpoch}-${end.microsecondsSinceEpoch}',
      () => loadCategoryPieRows(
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
      return const SoftCard(child: Text('请先选择账本'));
    }
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: '分类占比饼图'),
          const SizedBox(height: 14),
          PillTabs(
            items: const ['支出', '收入'],
            selectedIndex: _type == 'expense' ? 0 : 1,
            onChanged: (i) =>
                setState(() => _type = i == 0 ? 'expense' : 'income'),
          ),
          const SizedBox(height: 18),
          FutureBuilder<List<CategoryPieRow>>(
            future: _load(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text('加载失败：${snapshot.error}'),
                );
              }
              final data = snapshot.data;
              if (data == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                );
              }
              final total =
                  data.fold<int>(0, (sum, item) => sum + item.amount);
              if (data.isEmpty) {
                final label = _type == 'expense' ? '支出' : '收入';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: Text(
                      '暂无$label数据',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                );
              }
              return CategoryPieCardView(
                type: _type,
                total: total,
                data: data,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 卡片展示层（纯 UI，可独立预览 / 单测）：金额层级 + 饼图。
class CategoryPieCardView extends StatelessWidget {
  const CategoryPieCardView({
    super.key,
    required this.type,
    required this.total,
    required this.data,
    this.palette = defaultPalette,
  });

  /// 分类配色（沿用既有色板）
  static const List<Color> defaultPalette = <Color>[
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

  final String type;
  final int total;
  final List<CategoryPieRow> data;
  final List<Color> palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AmountHero(
          label: '占比总和 = ${type == 'expense' ? '总支出' : '总收入'}',
          amount: formatFen(total),
        ),
        const SizedBox(height: 16),
        LabeledPieChart(
          data: [
            for (var i = 0; i < data.length; i++)
              (
                name: data[i].name,
                value: data[i].amount.toDouble(),
                color: palette[i % palette.length],
              ),
          ],
        ),
      ],
    );
  }
}
