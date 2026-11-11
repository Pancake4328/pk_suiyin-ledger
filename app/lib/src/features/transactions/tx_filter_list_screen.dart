import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../features/accounts/accounts_providers.dart';
import '../../features/categories/categories_providers.dart';
import '../../shared/app_theme.dart';
import '../../shared/amount_format.dart';
import '../../shared/category_display.dart';
import '../../shared/day_group_header.dart';
import '../../shared/data_revision.dart';
import '../../shared/tx_pager.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/tx_list_tile.dart';
import '../journals/journals_providers.dart';
import 'transactions_controller.dart';
import 'tx_detail_screen.dart';

/// 三十六期 F4：通用「按条件筛选的流水列表」页。
///
/// 统计信息页的「逐月条数 / 分类条数 / 账户条数」点击后都进入本页，
/// 保证"点开的明细条数 == 汇总里的条数"（同一份内存流水过滤，口径同源）。
class TxFilterListScreen extends ConsumerStatefulWidget {
  const TxFilterListScreen({
    super.key,
    required this.title,
    this.description,
    this.categoryIds,
    this.accountId,
    this.type,
    this.start,
    this.end,
    this.onlyUncategorized = false,
    this.knownCategoryIds,
  });

  final String title;

  /// 副标题（如「2026 年 10 月 · 全部类型」），便于确认当前筛选条件。
  final String? description;

  /// 分类过滤（含后代由调用方展开）；null = 不限。
  final Set<int>? categoryIds;

  /// 账户过滤；null = 不限。
  final int? accountId;

  /// `expense` / `income` / `transfer`；null = 全部。
  final String? type;

  /// 时间范围（半开区间 [start, end)）；null = 不限。
  final DateTime? start;
  final DateTime? end;

  /// 只看未分类（`categoryId == null` 或分类已删除）的流水。
  final bool onlyUncategorized;

  /// 当前账本现存分类 id（判定"已删除分类"用）。
  final Set<int>? knownCategoryIds;

  @override
  ConsumerState<TxFilterListScreen> createState() =>
      _TxFilterListScreenState();
}

class _TxFilterListScreenState extends ConsumerState<TxFilterListScreen> {
  TxPager? _pager;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initPager());
    _scroll.addListener(_onScroll);
  }

  void _initPager() {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return;
    final pager = pagerForQuery(
      ref.read(databaseProvider),
      journalId: journalId,
      start: widget.start,
      end: widget.end,
      categoryIds: widget.categoryIds,
      accountId: widget.accountId,
      type: widget.type,
      onlyUncategorized: widget.onlyUncategorized,
      knownCategoryIds: widget.knownCategoryIds,
    );
    setState(() => _pager = pager);
    pager.reset().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _onScroll() {
    final pager = _pager;
    if (pager == null || pager.loading || !pager.hasMore) return;
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 240) {
      pager.loadMore().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _pager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 四十期 F1：数据变更后重置分页并重查
    ref.listen(dataRevisionProvider, (prev, next) {
      _initPager();
    });
    final categoryPathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final accountNames = <int, String>{
      for (final a in ref.watch(accountsControllerProvider)) a.id: a.name,
    };
    final pager = _pager;
    return _buildBody(
      context,
      pager?.rows ?? const <TransactionBrief>[],
      categoryPathNames: categoryPathNames,
      accountNames: accountNames,
      loading: pager == null || (pager.loading && pager.rows.isEmpty),
      loadingMore: pager?.loading == true && (pager?.rows.isNotEmpty ?? false),
      hasMore: pager?.hasMore ?? false,
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<TransactionBrief> rows, {
    required Map<int, String> categoryPathNames,
    required Map<int, String> accountNames,
    required bool loading,
    required bool loadingMore,
    required bool hasMore,
  }) {

    final expense = rows
        .where((t) => t.type == 'expense')
        .fold<int>(0, (s, t) => s + t.amount);
    final income = rows
        .where((t) => t.type == 'income')
        .fold<int>(0, (s, t) => s + t.amount);

    final byDay = <String, List<TransactionBrief>>{};
    for (final t in rows) {
      byDay
          .putIfAbsent(DateFormat('yyyy-MM-dd').format(t.datetime), () => [])
          .add(t);
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          16 + AppTokens.navFloatingInset,
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTokens.surfaceSunk,
              borderRadius: BorderRadius.circular(AppTokens.radiusControl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('共 ${rows.length} 笔',
                    style: Theme.of(context).textTheme.titleSmall),
                if (widget.description != null) ...[
                  const SizedBox(height: 2),
                  Text(widget.description!,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
                if (rows.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '支出 ${formatFen(expense)} · 收入 ${formatFen(income)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTokens.textSecondary,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (loading && rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (rows.isEmpty)
            const SectionCard(
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: '该条件下暂无流水',
                message: '换个条件或稍后再看',
              ),
            )
          else ...[
            for (final day in byDay.keys) ...[
              DayGroupHeader(
                day: day,
                totalText: dayGroupTotalText(byDay[day]!.map(
                    (TransactionBrief t) => (type: t.type, amount: t.amount))),
              ),
              SoftGroupCard(
                margin: EdgeInsets.zero,
                children: [
                  for (final t in byDay[day]!)
                    TxListTile(
                      timeText: DateFormat('HH:mm').format(t.datetime),
                      fallbackTitle: t.categoryId == null
                          ? '未分类'
                          // 四十期 F4：分类已删除的历史流水给出明确兜底名
                          : (categoryPathNames[t.categoryId] ?? '已删除分类'),
                      note: t.note,
                      subtitleSuffix: accountNames[t.accountId],
                      amountText: '${t.type == 'income' ? '+' : '-'}${formatFen(t.amount)}',
                      trailingTextColor: t.type == 'income'
                          ? AppTokens.incomeColor
                          : AppTokens.textPrimary,
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                TxDetailScreen(brief: t),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ],
          if (loadingMore)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (!hasMore && rows.length >= 40)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text('已加载全部 ${rows.length} 笔',
                    style: const TextStyle(
                        fontSize: 12, color: AppTokens.textTertiary)),
              ),
            ),
        ],
      ),
    );
  }
}
