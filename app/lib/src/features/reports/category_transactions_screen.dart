import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/day_group_header.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/tx_list_tile.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_providers.dart';
import '../transactions/tx_detail_screen.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';

/// 分类流水二级页（十一期 R4）：某一级分类（含其子分类）在洞察页时间区间内的流水，
/// 按天分组展示（与账单页/账户页同款式），顶部显示区间与合计。
class CategoryTransactionsScreen extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(transactionsControllerProvider);
    final categoryNames = <int, String>{
      for (final node in ref.watch(categoriesControllerProvider))
        node.category.id: node.category.name,
    };
    final categoryPathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final accountNames = <int, String>{
      for (final a in ref.watch(accountsControllerProvider)) a.id: a.name,
    };
    final txs = all
        .where((t) =>
            t.type == type &&
            t.categoryId != null &&
            categoryIds.contains(t.categoryId) &&
            !t.datetime.isBefore(start) &&
            !t.datetime.isAfter(end))
        .toList()
      ..sort((a, b) {
        final byTime = b.datetime.compareTo(a.datetime);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });

    final total = txs.fold<int>(0, (s, t) => s + t.amount);
    final byDay = <String, List<TransactionBrief>>{};
    for (final t in txs) {
      byDay
          .putIfAbsent(DateFormat('yyyy-MM-dd').format(t.datetime), () => [])
          .add(t);
    }

    return Scaffold(
      appBar: AppBar(title: Text(title)),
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
                  '${DateFormat('yyyy-MM-dd').format(start)} ~ '
                  '${DateFormat('yyyy-MM-dd').format(end)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const Spacer(),
                Text(
                  '${type == 'expense' ? '支出' : '收入'}合计 ${formatFen(total)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: txs.isEmpty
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
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => TxDetailScreen(brief: t),
                                  ),
                                ),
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
