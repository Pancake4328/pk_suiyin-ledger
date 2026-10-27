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
import '../../shared/tx_query_service.dart';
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

  /// 只看未分类（`categoryId == null`）的流水。
  final bool onlyUncategorized;

  @override
  ConsumerState<TxFilterListScreen> createState() =>
      _TxFilterListScreenState();
}

class _TxFilterListScreenState extends ConsumerState<TxFilterListScreen> {
  late Future<List<TransactionBrief>> _future;

  /// 三十七期 F2：按需查库（不再对全量内存 state 过滤）。
  Future<List<TransactionBrief>> _load() {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return Future.value(const []);
    return TxQueryService.query(
      ref.read(databaseProvider),
      journalId: journalId,
      start: widget.start,
      end: widget.end,
      categoryIds: widget.categoryIds,
      accountId: widget.accountId,
      type: widget.type,
      onlyUncategorized: widget.onlyUncategorized,
    );
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  Widget build(BuildContext context) {
    final categoryPathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final accountNames = <int, String>{
      for (final a in ref.watch(accountsControllerProvider)) a.id: a.name,
    };
    return FutureBuilder<List<TransactionBrief>>(
      future: _future,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <TransactionBrief>[];
        return _buildBody(context, rows,
            categoryPathNames: categoryPathNames,
            accountNames: accountNames,
            loading: snapshot.connectionState == ConnectionState.waiting);
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<TransactionBrief> rows, {
    required Map<int, String> categoryPathNames,
    required Map<int, String> accountNames,
    required bool loading,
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
          else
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
                          : (categoryPathNames[t.categoryId] ?? '未分类'),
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
      ),
    );
  }
}
