import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/day_group_header.dart';
import '../../shared/data_revision.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/tx_list_tile.dart';
import '../../data/database_provider.dart';
import '../../shared/tx_query_service.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/tx_detail_screen.dart';
import '../transactions/transactions_controller.dart';

/// 分类流水二级页（十一期 R4）：某一级分类（含其子分类）在洞察页时间区间内的流水，
/// 按天分组展示（与账单页/账户页同款式），顶部显示区间与合计。
class CategoryTransactionsScreen extends ConsumerStatefulWidget {
  const CategoryTransactionsScreen({
    super.key,
    required this.title,
    required this.categoryIds,
    required this.start,
    required this.end,
    required this.type,
  });

  final String title;
  final Set<int> categoryIds;
  final DateTime start;
  final DateTime end;
  final String type;

  @override
  ConsumerState<CategoryTransactionsScreen> createState() =>
      _CategoryTransactionsScreenState();
}

class _CategoryTransactionsScreenState
    extends ConsumerState<CategoryTransactionsScreen> {
  late Future<List<TransactionBrief>> _future;

  /// 三十七期 F2：改为**按需查库**（不再依赖全量内存 state，首屏只加载最近 N 条）。
  Future<List<TransactionBrief>> _load() {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return Future.value(const []);
    return TxQueryService.query(
      ref.read(databaseProvider),
      journalId: journalId,
      start: widget.start,
      end: widget.end,
      // 旧实现为"含 end 端点"，这里保持一致
      endInclusive: true,
      categoryIds: widget.categoryIds,
      type: widget.type,
    );
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    // 四十期 F1：数据变更后自动重查
    ref.listen(dataRevisionProvider, (prev, next) => _reload());
    final categoryNames = <int, String>{
      for (final node in ref.watch(categoriesControllerProvider))
        node.category.id: node.category.name,
    };
    final categoryPathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final accountNames = <int, String>{
      for (final a in ref.watch(accountsControllerProvider)) a.id: a.name,
    };
    return FutureBuilder<List<TransactionBrief>>(
      future: _future,
      builder: (context, snapshot) {
        final txs = snapshot.data ?? const <TransactionBrief>[];
        final total = txs.fold<int>(0, (s, t) => s + t.amount);
        final byDay = <String, List<TransactionBrief>>{};
        for (final t in txs) {
          byDay
              .putIfAbsent(DateFormat('yyyy-MM-dd').format(t.datetime), () => [])
              .add(t);
        }
        return _buildBody(
          context,
          txs: txs,
          total: total,
          byDay: byDay,
          categoryNames: categoryNames,
          categoryPathNames: categoryPathNames,
          accountNames: accountNames,
          loading: snapshot.connectionState == ConnectionState.waiting,
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required List<TransactionBrief> txs,
    required int total,
    required Map<String, List<TransactionBrief>> byDay,
    required Map<int, String> categoryNames,
    required Map<int, String> categoryPathNames,
    required Map<int, String> accountNames,
    required bool loading,
  }) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gapPage,
              12,
              AppTokens.gapPage,
              6,
            ),
            child: Row(
              children: [
                Text(
                  '${DateFormat('yyyy-MM-dd').format(widget.start)} ~ '
                  '${DateFormat('yyyy-MM-dd').format(widget.end)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const Spacer(),
                Text(
                  '${widget.type == 'expense' ? '支出' : '收入'}合计 ${formatFen(total)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: loading && txs.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : txs.isEmpty
                ? const Center(
                    child: EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: '该区间内本分类暂无流水',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.gapPage,
                      4,
                      AppTokens.gapPage,
                      16,
                    ),
                    children: [
                      for (final day in byDay.keys) ...[
                        DayGroupHeader(
                          day: day,
                          totalText: _dayTotal(byDay[day]!),
                        ),
                        // 三十二期 F1：间隔由日头条自身承担（去掉卡片下边距，
                        // 使日期/金额在两卡之间居中）。
                        SoftGroupCard(
                          margin: EdgeInsets.zero,
                          children: [
                            for (final t in byDay[day]!)
                              TxListTile(
                                timeText:
                                    DateFormat('HH:mm').format(t.datetime),
                                note: t.note,
                                fallbackTitle:
                                    categoryPathNames[t.categoryId] ??
                                        categoryNames[t.categoryId] ??
                                        '',
                                trailing: TxTrailingAmount(
                                  amountText: formatFen(t.amount),
                                  subText: [
                                    accountNames[t.accountId] ?? '',
                                    t.balanceAfter == null
                                        ? '余额待重算'
                                        : formatFen(t.balanceAfter!),
                                  ].where((s) => s.isNotEmpty).join(' '),
                                  amountColor: AppTokens.textPrimary,
                                ),
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => TxDetailScreen(brief: t),
                                    ),
                                  );
                                  // 详情页可能改了金额/分类 → 回来自查一遍
                                  await _reload();
                                },
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// 当日合计（收入 - 支出，含正负号）。
String _dayTotal(List<TransactionBrief> list) {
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
