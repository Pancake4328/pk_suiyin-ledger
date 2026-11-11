import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/data_revision.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/day_group_header.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/tx_list_tile.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_providers.dart';
import '../transactions/tx_detail_screen.dart';
import '../transactions/transactions_controller.dart';
import 'budgets_controller.dart';

/// 「预算流水」页：列出该预算周期内覆盖分类（含全部后代）的支出流水。
///
/// - 整体预算（[BudgetBrief.isOverall]）= 该周期内全部支出流水；
/// - 分类预算 = 该分类 + 全部后代；
/// - 时间倒序；页头展示预算名/周期/额度/已用/剩余，便于与洞察页卡片对照；
/// - 列表复用 [TxListTile] + [TxTrailingAmount]，序号金额合计 == 卡片消耗。
class BudgetTransactionsScreen extends ConsumerStatefulWidget {
  const BudgetTransactionsScreen({
    super.key,
    required this.budget,
    required this.spent,
    this.window,
  });

  final BudgetBrief budget;

  /// 卡片已算出的消耗（来自 [BudgetsController.spentThisPeriod]，保证口径一致）。
  final int spent;

  /// 三十五期 F2：由调用方（洞察页/账单页）传入**当前所选月对应的窗口**。
  /// 为空时退回"按今天算窗口"（兼容旧入口）。
  final BudgetWindow? window;

  @override
  ConsumerState<BudgetTransactionsScreen> createState() =>
      _BudgetTransactionsScreenState();
}

class _BudgetTransactionsScreenState
    extends ConsumerState<BudgetTransactionsScreen> {
  late Future<List<Transaction>> _future;
  late int _spent;

  @override
  void initState() {
    super.initState();
    _spent = widget.spent;
    _future = _compute();
  }

  BudgetWindow get _window =>
      widget.window ?? BudgetsController.windowOf(widget.budget);

  Future<List<Transaction>> _compute() {
    final b = widget.budget;
    final w = _window;
    return BudgetsController.transactionsThisPeriod(
      ref.read(databaseProvider),
      journalId: b.journalId,
      categoryIds: b.categoryIds,
      period: b.period,
      periodStart: w.start,
      periodEnd: w.end,
    );
  }

  /// 从详情页返回后刷新：流水可能被编辑/删除，重算列表与已用额度。
  Future<void> _reload() async {
    final b = widget.budget;
    final w = _window;
    final spent = await BudgetsController.spentThisPeriod(
      ref.read(databaseProvider),
      journalId: b.journalId,
      categoryIds: b.categoryIds,
      period: b.period,
      periodStart: w.start,
      periodEnd: w.end,
    );
    if (!mounted) return;
    setState(() {
      _spent = spent;
      _future = _compute();
    });
  }

  @override
  Widget build(BuildContext context) {
    // 四十期 F1：数据变更后重查本期流水
    ref.listen(dataRevisionProvider, (prev, next) => _reload());
    final b = widget.budget;
    final accounts = ref.watch(accountsControllerProvider);
    final categoryNodes = ref.watch(categoriesControllerProvider);
    final categoryPathNames = buildCategoryPathNames(categoryNodes);
    // 分类 id → 图标：复用共享平铺，行内显示该笔实际分类的图标。
    final categoryIcons = <int, String>{
      for (final item in flattenCategoryTree(categoryNodes))
        item.node.category.id: item.node.category.icon,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('预算流水')),
      body: FutureBuilder<List<Transaction>>(
        future: _future,
        builder: (context, snapshot) {
          final rows = snapshot.data ?? const <Transaction>[];
          // 与账单页一致：按天分组（倒序），日头复用共享 DayGroupHeader。
          final byDay = <String, List<Transaction>>{};
          for (final t in rows) {
            byDay
                .putIfAbsent(DateFormat('yyyy-MM-dd').format(t.datetime), () => [])
                .add(t);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gapPage,
              12,
              AppTokens.gapPage,
              16 + AppTokens.navFloatingInset,
            ),
            children: [
              _header(context, b),
              const SizedBox(height: 12),
              if (snapshot.connectionState == ConnectionState.waiting)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (rows.isEmpty)
                const SectionCard(
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: '本期暂无流水',
                    message: '该预算周期内没有匹配的支出',
                  ),
                )
              else ...[
                for (final day in byDay.keys) ...[
                  DayGroupHeader(
                    day: day,
                    totalText: dayGroupTotalText(
                      byDay[day]!.map((t) => (type: t.type, amount: t.amount)),
                    ),
                  ),
                  // 三十二期 F1：间隔由日头条自身承担（去掉卡片下边距，使
                  // 日期/金额在两卡之间居中）。
                  SoftGroupCard(
                    margin: EdgeInsets.zero,
                    children: [
                      for (final t in byDay[day]!)
                        _tile(context, t, accounts, categoryPathNames,
                            categoryIcons),
                    ],
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, BudgetBrief b) {
    final remaining = b.amount - _spent;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${b.categoryName}预算',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _periodLabel(b.period),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _rangeText(b),
            style: const TextStyle(fontSize: 12, color: AppTokens.textTertiary),
          ),
          const SizedBox(height: 12),
          MetricGrid(
            columns: 3,
            centered: true,
            showDots: false,
            compact: true,
            items: [
              MetricItem(
                label: '额度',
                value: formatFen(b.amount),
              ),
              MetricItem(
                label: '已用',
                value: formatFen(_spent),
                valueColor: AppTokens.colorForTxType(
                  'expense',
                  amountSign: -1,
                ),
              ),
              MetricItem(
                label: '剩余',
                value: formatFen(remaining),
                valueColor: remaining < 0
                    ? const Color(0xFFC0654F)
                    : const Color(0xFF3E9C6D),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    Transaction t,
    List<AccountBrief> accounts,
    Map<int, String> categoryPathNames,
    Map<int, String> categoryIcons,
  ) {
    final accountName = accounts
            .where((a) => a.id == t.accountId)
            .firstOrNull
            ?.name ??
        '';
    final categoryIcon = categoryIcons[t.categoryId];
    return TxListTile(
      fallbackTitle: categoryPathNames[t.categoryId] ??
          (t.categoryId == null ? '未分类' : '已删分类'),
      timeText: DateFormat('MM-dd HH:mm').format(t.datetime),
      // 行内显示该笔实际分类的图标（与账单页同款圆底图标；无分类时回退支出箭头）。
      leading: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: categoryIcon != null
            ? StoredIcon(
                categoryIcon,
                size: 20,
                fallback: AppIcons.fallbackCategory,
              )
            : Icon(
                Icons.north_east,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
      ),
      trailing: TxTrailingAmount(
        amountText: _amountText(t.type, t.amount),
        subText: '$accountName ${_balanceText(t.balanceAfter)}',
        amountColor: AppTokens.colorForTxType(t.type, amountSign: t.amount.sign),
      ),
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                TxDetailScreen(brief: TransactionBrief.fromTransaction(t)),
          ),
        );
        if (mounted) await _reload();
      },
    );
  }

  String _periodLabel(BudgetPeriod period) => period.label;

  String _rangeText(BudgetBrief b) {
    // 三十四期 F1：区间文案与统计窗口同源；三十五期 F2：窗口由调用方传入（随所选月）。
    final w = _window;
    final start = w.start;
    final lastDay = w.end.subtract(const Duration(days: 1));
    return '${DateFormat('yyyy-MM-dd').format(start)} ~ '
        '${DateFormat('yyyy-MM-dd').format(lastDay)}';
  }

  String _amountText(String type, int amount) {
    if (type == 'expense') return '-${formatFen(amount)}';
    if (type == 'income') return '+${formatFen(amount)}';
    if (type == 'adjust') {
      final sign = amount >= 0 ? '+' : '-';
      return sign + formatFen(amount.abs());
    }
    return formatFen(amount.abs());
  }

  String _balanceText(int? balanceAfter) =>
      balanceAfter == null ? '余额待重算' : formatFen(balanceAfter);
}
