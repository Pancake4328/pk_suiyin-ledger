import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../data/running_balance.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../shared/ui/tag_pill.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budgets_controller.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_providers.dart';
import '../goals/goals_providers.dart';
import '../journals/journals_management_screen.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import 'tx_detail_screen.dart';
import 'search_screen.dart';

IconData _ledgerTypeIcon(String type) => switch (type) {
      'expense' => Icons.north_east,
      'income' => Icons.south_west,
      'transfer' || 'transfer_in' || 'transfer_out' => Icons.swap_horiz,
      _ => Icons.tune,
    };

Color _ledgerTypeColor(String type) => switch (type) {
      'expense' => Colors.red,
      'income' => Colors.green,
      'transfer' || 'transfer_in' || 'transfer_out' => AppTokens.textSecondary,
      _ => Colors.orange,
    };

String _ledgerAmountText(String type, int amount) {
  if (type == 'transfer' || type == 'transfer_in' || type == 'transfer_out') {
    return formatFen(amount.abs());
  }
  if (type == 'adjust') {
    final sign = amount >= 0 ? '+' : '-';
    return sign + formatFen(amount.abs());
  }
  final sign = type == 'expense' ? '-' : '+';
  return sign + formatFen(amount);
}

/// 账单页：账本名(→账本管理)+搜索(→搜索页)+年月选择+收支结余+按月分组流水。
class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key, this.scaffoldKey});

  /// 主壳传入的 Scaffold key：系统返回键可据此优先关闭侧滑 Drawer。
  final GlobalKey<ScaffoldState>? scaffoldKey;

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int? _filterTagId;
  Set<int> _filterTxIds = const {};

  /// 逐笔余额：键=流水 id，值=该笔发生后的账户余额（分）。
  Map<int, int> _runningBalances = const {};

  /// 用于判断是否需要重算逐笔余额（流水集合或账户余额变化时重算）。
  int _runningSignature = 0;

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2020, 1),
      lastDate: DateTime(now.year, now.month),
      helpText: '选择月份',
      initialDatePickerMode: DatePickerMode.year,
    );
    if (picked != null && mounted) {
      setState(() => _month = DateTime(picked.year, picked.month));
    }
  }

  /// 侧滑 Drawer 内新建账本（创建后自动切换）。
  Future<void> _createJournal() async {
    final messenger = ScaffoldMessenger.of(context);
    final nameCtrl = TextEditingController();
    String? pickedIcon;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('新建账本'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: '账本名称', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              IconPickerField(
                value: pickedIcon,
                fallback: AppIcons.fallbackCategory,
                onChanged: (v) => setLocal(() => pickedIcon = v),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
                child: const Text('创建')),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final created = await ref
          .read(journalsControllerProvider.notifier)
          .create(name, icon: pickedIcon ?? 'material:category');
      if (!mounted) return;
      Navigator.pop(context); // 关 Drawer
      messenger.showSnackBar(const SnackBar(content: Text('账本已创建')));
      final jn = ref.read(journalsControllerProvider.notifier);
      jn.setCurrentJournal(created.id); // 同步切换
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      await ref.read(goalsControllerProvider.notifier).load();
      await ref.read(categoriesControllerProvider.notifier).load();
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _selectTag(int? tagId) async {
    setState(() => _filterTagId = tagId);
    if (tagId == null) {
      setState(() => _filterTxIds = const {});
      return;
    }
    final db = ref.read(databaseProvider);
    final rows = await (db.select(db.txTags)
          ..where((t) => t.tagId.equals(tagId)))
        .get();
    if (!mounted) return;
    setState(() => _filterTxIds = {for (final r in rows) r.txId});
  }

  @override
  Widget build(BuildContext context) {
    final journals = ref.watch(journalsControllerProvider);
    final journalCtrl = ref.read(journalsControllerProvider.notifier);
    final transactions = ref.watch(transactionsControllerProvider);
    final accounts = ref.watch(accountsControllerProvider);

    // 流水集合或账户余额发生变化时，重算逐笔余额（编辑/删除/新增后自动刷新）。
    final runningSig = Object.hash(
      transactions.length,
      transactions.fold<int>(0, (s, t) => s + t.id),
      accounts.length,
      accounts.fold<int>(0, (s, a) => s + a.balance),
    );
    if (runningSig != _runningSignature) {
      _runningSignature = runningSig;
      Future.microtask(_refreshRunningBalances);
    }
    final categoryNodes = ref.watch(categoriesControllerProvider);

    final journalName = journals.isEmpty
        ? '记账'
        : (journals.firstWhere(
            (j) => j.id == journalCtrl.currentJournalId,
            orElse: () => journals.first,
          )).name;

    final allCategories = <int, String>{
      for (final node in _flattenAll(categoryNodes))
        node.category.id: node.category.name,
    };
    final allCategoryIcons = <int, String>{
      for (final node in _flattenAll(categoryNodes))
        node.category.id: node.category.icon,
    };

    final monthTx = transactions
        .where((t) =>
            t.datetime.year == _month.year && t.datetime.month == _month.month)
        .toList();
    final visibleTx = _filterTagId == null
        ? monthTx
        : monthTx.where((t) => _filterTxIds.contains(t.id)).toList();

    var income = 0;
    var expense = 0;
    for (final t in visibleTx) {
      if (t.type == 'income') {
        income += t.amount;
      } else if (t.type == 'expense') {
        expense += t.amount;
      }
    }
    final balance = income - expense;
    final expenseAmount = visibleTx
        .where((t) => t.type == 'expense')
        .fold<int>(0, (sum, t) => sum + t.amount);

    final byDay = <String, List<TransactionBrief>>{};
    for (final t in visibleTx) {
      final key = DateFormat('yyyy-MM-dd').format(t.datetime);
      byDay.putIfAbsent(key, () => []).add(t);
    }

    return Scaffold(
      key: widget.scaffoldKey,
      appBar: AppBar(
        title: Text(journalName),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconBubbleButton(
              icon: Icons.search,
              tooltip: '搜索',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SearchScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Text('账本', style: Theme.of(context).textTheme.titleLarge),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.settings_outlined, size: 20),
                      tooltip: '账本管理',
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const JournalsManagementScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  children: [
                    for (final j in journals)
                      SoftListTile(
                        title: j.name,
                        subtitle: j.id == journalCtrl.currentJournalId
                            ? '当前账本'
                            : null,
                        trailing: Icon(
                          j.id == journalCtrl.currentJournalId
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: j.id == journalCtrl.currentJournalId
                              ? Colors.teal
                              : Colors.grey,
                        ),
                        showChevron: false,
                        onTap: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            journalCtrl
                                .setCurrentJournal(j.id);
                          } on StateError catch (e) {
                            messenger.showSnackBar(
                                SnackBar(content: Text(e.message)));
                          }
                          if (!context.mounted) return;
                          Navigator.pop(context);
                          await ref
                              .read(transactionsControllerProvider.notifier)
                              .load();
                          await ref
                              .read(accountsControllerProvider.notifier)
                              .load();
                          await ref
                              .read(budgetsControllerProvider.notifier)
                              .load();
                          await ref
                              .read(goalsControllerProvider.notifier)
                              .load();
                          await ref
                              .read(categoriesControllerProvider.notifier)
                              .load();
                        },
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              SoftListTile(
                icon: Icons.add_circle_outline,
                iconColor: Colors.teal,
                title: '新建账本',
                onTap: _createJournal,
              ),
            ],
          ),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusCard),
              boxShadow: AppTokens.cardShadow,
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.chevron_left, size: 20),
                      onPressed: _month.isAfter(DateTime(2020, 1))
                          ? () => setState(() => _month =
                              DateTime(_month.year, _month.month - 1))
                          : null,
                    ),
                    InkWell(
                      onTap: _pickMonth,
                      child: Text(
                        '${_month.month}月',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.chevron_right, size: 20),
                      onPressed: _month.isBefore(
                              DateTime(DateTime.now().year, DateTime.now().month))
                          ? () => setState(() => _month =
                              DateTime(_month.year, _month.month + 1))
                          : null,
                    ),
                  ],
                ),
                const Divider(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: MetricGrid(
                    columns: 3,
                    centered: true,
                    showDots: false,
                    compact: true,
                    items: [
                      MetricItem(
                        label: '支出',
                        value: formatFen(expense),
                        valueColor: const Color(0xFFC0654F),
                      ),
                      MetricItem(
                        label: '收入',
                        value: formatFen(income),
                        valueColor: const Color(0xFF3E9C6D),
                      ),
                      MetricItem(
                        label: '结余',
                        value: formatFen(balance),
                        valueColor: balance >= 0
                            ? Theme.of(context).colorScheme.primary
                            : const Color(0xFFD08C3F),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (ref.watch(tagsControllerProvider).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TagPill(
                    label: '全部',
                    selected: _filterTagId == null,
                    onTap: () => _selectTag(null),
                  ),
                  for (final tag in ref.watch(tagsControllerProvider))
                    TagPill(
                      label: tag.name,
                      selected: _filterTagId == tag.id,
                      onTap: () => _selectTag(tag.id),
                    ),
                ],
),
          ),
          _budgetCard(context, expenseAmount),
          Expanded(
            child: visibleTx.isEmpty
                ? const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: '本月暂无流水',
                    message: '点击「记账」开始记录第一笔',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
                    children: [
                      for (final day in byDay.keys) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                          child: Row(
                            children: [
                              Text(
                                day,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppTokens.textSecondary,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _dayTotal(byDay[day]!),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTokens.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SoftGroupCard(
                          margin: const EdgeInsets.only(bottom: 12),
                          children: [
                            for (final t in byDay[day]!)
                              SoftListTile(
                                title: allCategories[t.categoryId] ?? '—',
                                subtitle:
                                    DateFormat('HH:mm').format(t.datetime),
                                leading: Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: allCategoryIcons[t.categoryId] != null
                                      ? StoredIcon(
                                          allCategoryIcons[t.categoryId],
                                          size: 20,
                                          fallback: AppIcons.fallbackCategory,
                                        )
                                      : Icon(
                                          _ledgerTypeIcon(t.type),
                                          size: 20,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                ),
                                trailing: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 132),
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.end,
                                    children: [
                                      AmountText(
                                        _ledgerAmountText(t.type, t.amount),
                                        size: AmountSize.body,
                                        color: _ledgerTypeColor(t.type),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${_accountNameOf(t.accountId)} ${formatFen(_runningBalanceOf(t.id, t.accountId))}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: AppTokens.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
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

  String _accountNameOf(int accountId) {
    return ref
            .read(accountsControllerProvider)
            .where((a) => a.id == accountId)
            .firstOrNull
            ?.name ??
        '';
  }

  /// 账户当前余额（分）；找不到账户返回 0。
  int _accountBalanceOf(int accountId) {
    final accounts = ref.watch(accountsControllerProvider);
    for (final a in accounts) {
      if (a.id == accountId) return a.balance;
    }
    return 0;
  }

  /// 重算逐笔余额（账户维度：以「最新一笔 == 账户当前余额」为锚点回推）。
  Future<void> _refreshRunningBalances() async {
    final db = ref.read(databaseProvider);
    final rows = await db.select(db.transactions).get();
    final accounts = ref.read(accountsControllerProvider);

    final byAccount = <int, List<BalanceRow>>{};
    for (final t in rows) {
      (byAccount[t.accountId] ??= <BalanceRow>[]).add(
        BalanceRow(
          id: t.id,
          datetime: t.datetime,
          type: t.type,
          amount: t.amount,
        ),
      );
    }

    final result = <int, int>{};
    for (final a in accounts) {
      final list = byAccount[a.id];
      if (list == null || list.isEmpty) continue;
      result.addAll(
        runningBalancesAfter(list, currentBalance: a.balance),
      );
    }

    if (!mounted) return;
    setState(() => _runningBalances = result);
  }

  /// 某笔流水发生后的余额（分）；缺失时回退为账户当前余额。
  int _runningBalanceOf(int txId, int accountId) =>
      _runningBalances[txId] ?? _accountBalanceOf(accountId);

  /// 某条预算在当月已用：整体预算（categoryId 空）=当月全部支出；分类预算=该分类当月支出。
  int _budgetUsed(BudgetBrief b) {
    final txs = ref.watch(transactionsControllerProvider);
    final monthTx = txs.where((t) =>
        t.datetime.year == _month.year && t.datetime.month == _month.month);
    if (b.categoryIds.isEmpty) {
      return monthTx
          .where((t) => t.type == 'expense')
          .fold<int>(0, (sum, t) => sum + t.amount);
    }
    return monthTx
        .where((t) =>
            t.type == 'expense' && b.categoryIds.contains(t.categoryId))
        .fold<int>(0, (sum, t) => sum + t.amount);
  }

  /// 本月预算卡：总预算 / 各项预算 / 本月剩余天数 / 已用-剩余（转账不计）。
  Widget _budgetCard(BuildContext context, int expenseUsed) {
    final budgets = ref.watch(budgetsControllerProvider);
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final remainDays = lastDay - now.day + 1;
    final monthBudgets = budgets
        .where((b) => b.period == BudgetPeriod.month)
        .toList();
    final hasOverall =
        monthBudgets.any((b) => b.categoryIds.isEmpty);
    // 有整体预算：总预算=整体额度（不叠加分类）；无整体：总预算=分类合计
    final totalBudget = hasOverall
        ? monthBudgets
            .where((b) => b.categoryIds.isEmpty)
            .fold<int>(0, (sum, b) => sum + b.amount)
        : monthBudgets.fold<int>(0, (sum, b) => sum + b.amount);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('本月预算',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('剩余 $remainDays 天',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
          const SizedBox(height: 8),
          if (budgets.isEmpty)
            const Text('暂无预算（洞察页可创建）',
                style: TextStyle(fontSize: 12, color: Colors.grey))
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasOverall ? '总预算' : '总预算（分类合计）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      formatFen(totalBudget),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '已用 ${formatFen(expenseUsed)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTokens.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '剩余 ${formatFen(totalBudget - expenseUsed)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: totalBudget - expenseUsed < 0
                            ? const Color(0xFFC0654F)
                            : const Color(0xFF3E9C6D),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (!hasOverall && monthBudgets.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('未设整体预算——总预算为分类合计，可在预算设置中新建整体预算',
                    style: TextStyle(fontSize: 11, color: Colors.grey)),
              ),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: totalBudget > 0
                  ? (expenseUsed / totalBudget).clamp(0.0, 1.0)
                  : 0,
              backgroundColor: Theme.of(context).colorScheme.surface,
            ),
            const Divider(height: 12),
            for (final b in budgets.where((b) =>
                b.period == BudgetPeriod.month && !b.isOverall)) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            b.categoryName,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          '已用 ${formatFen(_budgetUsed(b))} / 预算 ${formatFen(b.amount)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    LinearProgressIndicator(
                      value: b.amount > 0
                          ? (_budgetUsed(b) / b.amount).clamp(0.0, 1.0)
                          : 0,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  String _dayTotal(List<TransactionBrief> list) {
    var income = 0;
    var expense = 0;
    for (final t in list) {
      if (t.type == 'income') {
        income += t.amount;
      } else if (t.type == 'expense') {
        expense += t.amount;
      }
    }
    final v = income - expense;
    final sign = v >= 0 ? '+' : '-';
    return '$sign${formatFen(v.abs())}';
  }

  static List<dynamic> _flattenAll(List<dynamic> nodes) {
    final result = <dynamic>[];
    for (final node in nodes) {
      result.add(node);
      result.addAll(_flattenAll(node.children ?? const []));
    }
    return result;
  }
}
