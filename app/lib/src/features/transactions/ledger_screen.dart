import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_startup.dart';
import '../../shared/data_revision.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/day_group_header.dart';
import '../../shared/tx_query_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../shared/ui/tag_pill.dart';
import '../../shared/ui/tx_list_tile.dart';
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

/// 账单页单条预算的展示用量（额度 / 消耗 / 剩余 / 百分比）。
///
/// [spent] 与洞察页同源：由 [BudgetsController.spentThisPeriod] 计算
/// —— 分类预算 = 该分类 + 全部后代的区间支出；整体预算 = 该周期全部支出。
class LedgerBudgetUsage {
  const LedgerBudgetUsage({required this.budget, required this.spent});

  final BudgetBrief budget;
  final int spent;

  int get remaining => budget.amount - spent;

  double get ratio => budget.amount > 0 ? spent / budget.amount : 0;
}

/// 账单页预算卡的展示数据。
///
/// 顺序复用 [BudgetsController.orderedForDisplay]，消耗逐条复用
/// [BudgetsController.spentThisPeriod]，与洞察页 / 主页**同一真源**、逐项一致。
class LedgerBudgetUsageData {
  const LedgerBudgetUsageData({required this.items, required this.overallSpent});

  final List<LedgerBudgetUsage> items;

  /// 卡片顶部「总预算」行已用：
  /// 有整体预算 = 整体预算消耗；无整体预算 = 该周期全部支出（无分类归属也计入）。
  final int overallSpent;

  Map<int, int> get spentByBudgetId =>
      {for (final item in items) item.budget.id: item.spent};

  static Future<LedgerBudgetUsageData> compute(
    AppDatabase db, {
    required List<BudgetBrief> budgets,
    DateTime? reference,
  }) async {
    final ordered = BudgetsController.orderedForDisplay(budgets);
    final items = <LedgerBudgetUsage>[];
    var overallSpent = 0;
    for (final b in ordered) {
      // 三十四期 F1：窗口唯一口径；三十五期 F2：reference = 所选月 1 号。
      final w = BudgetsController.windowOf(b, reference: reference);
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: b.journalId,
        categoryIds: b.categoryIds,
        period: b.period,
        periodStart: w.start,
        periodEnd: w.end,
      );
      if (b.isOverall) overallSpent += spent;
      items.add(LedgerBudgetUsage(budget: b, spent: spent));
    }
    // 无整体预算时，顶部「总预算（分类合计）」的已用仍取**同一窗口**的全部支出
    // （三十四期 F1：原实现用"当月 1 号"另起一套口径，已收敛到 windowOf）。
    if (ordered.isNotEmpty && !ordered.any((b) => b.isOverall)) {
      final first = ordered.first;
      final w = BudgetsController.windowOf(first, reference: reference);
      overallSpent = await BudgetsController.spentThisPeriod(
        db,
        journalId: first.journalId,
        categoryIds: const [],
        period: first.period,
        periodStart: w.start,
        periodEnd: w.end,
      );
    }
    return LedgerBudgetUsageData(items: items, overallSpent: overallSpent);
  }
}

/// 账单页「本月预算」卡（布局与既有一致，仅消耗口径改为复用共享真源）。
///
/// 展示顺序复用 [BudgetsController.orderedForDisplay]；逐条消耗由
/// [LedgerBudgetUsageData.compute] 调用 [BudgetsController.spentThisPeriod] 得到，
/// 与洞察页 / 主页逐项一致；已无本地口径函数。
class LedgerBudgetCard extends ConsumerWidget {
  const LedgerBudgetCard({super.key, this.reference});

  /// 三十五期 F2：页面所选月的参考日（null = 今天所在月）。
  final DateTime? reference;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = BudgetsController.orderedForDisplay(
      ref
          .watch(budgetsControllerProvider)
          .where((b) => b.period == BudgetPeriod.month)
          .toList(),
    );
    final db = ref.read(databaseProvider);
    final now = DateTime.now();
    final ref0 = reference ?? DateTime(now.year, now.month, 1);
    final isCurrentMonth = ref0.year == now.year && ref0.month == now.month;
    final lastDay = DateTime(ref0.year, ref0.month + 1, 0).day;
    final remainDays = lastDay - now.day + 1;
    final hasOverall = budgets.any((b) => b.isOverall);
    // 有整体预算：总预算=整体额度（不叠加分类）；无整体：总预算=分类合计
    final totalBudget = hasOverall
        ? budgets
            .where((b) => b.isOverall)
            .fold<int>(0, (sum, b) => sum + b.amount)
        : budgets.fold<int>(0, (sum, b) => sum + b.amount);

    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        4,
        AppTokens.gapPage,
        4,
      ),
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
              Text(
                isCurrentMonth ? '本月预算' : '${ref0.month} 月预算',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                isCurrentMonth ? '剩余 $remainDays 天' : '${ref0.year}/${ref0.month}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (budgets.isEmpty)
            const Text('暂无预算（洞察页可创建）',
                style: TextStyle(fontSize: 12, color: Colors.grey))
          else
            FutureBuilder<LedgerBudgetUsageData>(
              future: LedgerBudgetUsageData.compute(
                db,
                budgets: budgets,
                reference: reference,
              ),
              builder: (context, snapshot) {
                final expenseUsed = snapshot.data?.overallSpent ?? 0;
                final spentByBudgetId =
                    snapshot.data?.spentByBudgetId ?? const <int, int>{};
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!hasOverall && budgets.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Text(
                            // 三十二期 F5（I6 / D8）：双横杠改单横杠，并略缩用词，
                            // 语义保留（未设整体预算 / 总预算=分类合计 / 可新建）；
                            // maxLines:1 保证常见机型宽度下单行不换行。
                            '未设整体预算 - 总预算为分类合计，可在预算设置中新建',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                    for (final b in budgets.where((b) => !b.isOverall)) ...[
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
                                  '已用 ${formatFen(spentByBudgetId[b.id] ?? 0)} / 预算 ${formatFen(b.amount)}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            LinearProgressIndicator(
                              value: b.amount > 0
                                  ? ((spentByBudgetId[b.id] ?? 0) / b.amount)
                                      .clamp(0.0, 1.0)
                                  : 0,
                            ),
                          ],
                        ),
                      ),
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

  /// 三十七期 F2/F3：当前月流水按需查库 + **keyset 分页**（滚到底继续加载）。
  List<TransactionBrief> _monthTx = const [];
  bool _monthLoading = false;
  bool _hasMore = false;
  bool _loadingMore = false;

  /// 三十八期 F3：加载失败要**显式提示**（此前静默保留旧数据 → "月份变了数据还是原来的"）。
  String? _loadError;

  /// 竞态 token：快速切月只接受最新一次请求的响应。
  int _loadSeq = 0;

  /// 三十九期 F1：已成功加载的账本 id（用于"账本就绪/切换"时去重）。
  int? _loadedJournalId;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMonth());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore || !_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 240) {
      _loadMoreMonth();
    }
  }

  Future<void> _loadMonth({bool clear = false}) async {
    final seq = ++_loadSeq;
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      // 三十九期 F1：冷启动时账本可能还没加载完 —— 保持"加载中"状态，
      // 等 journals 就绪后由 build 里的监听自动补跑（不再需要用户下拉刷新）。
      if (mounted) {
        setState(() {
          _monthTx = const [];
          _loadError = null;
          _monthLoading = true;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _monthLoading = true;
        _loadError = null;
        if (clear) {
          _monthTx = const [];
          _hasMore = false;
        }
      });
    }
    try {
      final rows = await TxQueryService.byMonth(
        ref.read(databaseProvider),
        journalId: journalId,
        month: _month,
        limit: _pageSize,
      );
      // 三十八期 F3：过期响应直接丢弃（用户可能已切到别的月份）
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _monthTx = rows;
        _hasMore = rows.length >= _pageSize;
        _monthLoading = false;
        _loadedJournalId = journalId;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _monthTx = const [];
        _hasMore = false;
        _monthLoading = false;
        _loadError = '本月流水加载失败，请重试';
      });
      debugPrint('LedgerScreen 本月流水加载失败: $e');
    }
  }

  Future<void> _loadMoreMonth() async {
    if (_monthTx.isEmpty) return;
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return;
    final seq = _loadSeq;
    setState(() => _loadingMore = true);
    final last = _monthTx.last;
    try {
      final rows = await TxQueryService.query(
        ref.read(databaseProvider),
        journalId: journalId,
        start: DateTime(_month.year, _month.month),
        end: DateTime(_month.year, _month.month + 1),
        cursorDatetime: last.datetime,
        cursorId: last.id,
        limit: _pageSize,
      );
      if (!mounted || seq != _loadSeq) return;
      final existing = {for (final r in _monthTx) r.id};
      setState(() {
        _monthTx = [
          ..._monthTx,
          ...rows.where((r) => !existing.contains(r.id)),
        ];
        _hasMore = rows.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showAppToast(context, '加载更多失败，请重试');
      debugPrint('LedgerScreen 加载更多失败: $e');
    }
  }

  /// 三十八期 F3：月份左右箭头此前只改 `_month` 不重查 → 数据仍是旧月。
  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    setState(() => _month = next);
    _loadMonth(clear: true);
  }

  static const int _pageSize = 200;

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
      await _loadMonth(clear: true);
    }
  }

  /// 侧滑 Drawer 内新建账本（创建后自动切换）。
  Future<void> _createJournal() async {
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
      showAppToast(context, '账本已创建');
      final jn = ref.read(journalsControllerProvider.notifier);
      jn.setCurrentJournal(created.id); // 同步切换
      await ref.read(transactionsControllerProvider.notifier).loadInitial();
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      await ref.read(goalsControllerProvider.notifier).load();
      await ref.read(categoriesControllerProvider.notifier).load();
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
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

  /// 下拉刷新：重新载入当前账本流水及关联数据（与账本切换同款）。
  Future<void> _refresh() async {
    await ref.read(transactionsControllerProvider.notifier).loadInitial();
    await _loadMonth(clear: true);
    await ref.read(accountsControllerProvider.notifier).load();
    await ref.read(budgetsControllerProvider.notifier).load();
    await ref.read(goalsControllerProvider.notifier).load();
    await ref.read(categoriesControllerProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    // 三十九期 F1：冷启动时序修复 —— 页面可能先于 journals 加载完成而首查落空。
    // 启动就绪、或账本首次可用/切换时，自动补一次按月加载（无需用户下拉刷新）。
    ref.listen(appStartupProvider, (prev, next) {
      if (next != AppStartupState.ready) return;
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      if (journalId != null && journalId != _loadedJournalId) {
        _loadMonth(clear: true);
      }
    });
    // 四十期 F1：任何数据变更（记账/编辑/删除/周期生成/导入/恢复）→ 自动重查当月
    ref.listen(dataRevisionProvider, (prev, next) {
      _loadMonth(clear: true);
    });
    ref.listen(journalsControllerProvider, (prev, next) {
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      if (journalId != null && journalId != _loadedJournalId) {
        _loadMonth(clear: true);
      }
    });
    final journals = ref.watch(journalsControllerProvider);
    final journalCtrl = ref.read(journalsControllerProvider.notifier);
    // 三十七期 F2：本月流水来自按需查询（_monthTx），不再过滤全量 state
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
    final categoryPathNames = buildCategoryPathNames(categoryNodes);
    final allCategoryIcons = <int, String>{
      for (final node in _flattenAll(categoryNodes))
        node.category.id: node.category.icon,
    };

    final monthTx = _monthTx;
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
                          try {
                            journalCtrl
                                .setCurrentJournal(j.id);
                          } on StateError catch (e) {
                            showAppToast(context, e.message);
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
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(
                  AppTokens.gapPage,
                  8,
                  AppTokens.gapPage,
                  4,
                ),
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
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                          icon: const Icon(Icons.chevron_left, size: 20),
                          onPressed: _month.isAfter(DateTime(2020, 1))
                              ? () => _shiftMonth(-1)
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
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                          icon: const Icon(Icons.chevron_right, size: 20),
                          onPressed: _month.isBefore(DateTime(
                                  DateTime.now().year, DateTime.now().month))
                              ? () => _shiftMonth(1)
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
                            valueColor: AppTokens.expenseColor,
                          ),
                          MetricItem(
                            label: '收入',
                            value: formatFen(income),
                            valueColor: AppTokens.incomeColor,
                          ),
                          MetricItem(
                            label: '结余',
                            value: formatFen(balance),
                            valueColor: AppTokens.balanceColor,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (ref.watch(tagsControllerProvider).isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.gapPage,
                    6,
                    AppTokens.gapPage,
                    6,
                  ),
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
              ),
            SliverToBoxAdapter(
              child: LedgerBudgetCard(reference: DateTime(_month.year, _month.month, 1)),
            ),
            if (_loadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ),
            if (_loadError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!,
                          style: const TextStyle(
                              fontSize: 13, color: AppTokens.textSecondary)),
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        onPressed: () => _loadMonth(clear: true),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_monthLoading && visibleTx.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (visibleTx.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: '本月暂无流水',
                  message: '点击「记账」开始记录第一笔',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.gapPage,
                  2,
                  AppTokens.gapPage,
                  16 + AppTokens.navFloatingInset,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    for (final day in byDay.keys) ...[
                      DayGroupHeader(
                        day: day,
                        totalText: _dayTotal(byDay[day]!),
                      ),
                      // 三十二期 F1：日头条自身（22）即为相邻两卡之间的纵向
                      // 间隔，去掉卡片额外下边距，使日期/金额在两卡间居中。
                      SoftGroupCard(
                        margin: EdgeInsets.zero,
                        children: [
                          for (final t in byDay[day]!)
                            TxListTile(
                              fallbackTitle: categoryPathNames[t.categoryId] ??
                                  allCategories[t.categoryId] ??
                                  '未分类',
                              timeText: DateFormat('HH:mm').format(t.datetime),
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
                                        color:
                                            Theme.of(context).colorScheme.primary,
                                      ),
                              ),
                              trailing: TxTrailingAmount(
                                amountText: _ledgerAmountText(t.type, t.amount),
                                subText:
                                    '${_accountNameOf(t.accountId)} ${_balanceAfterText(t.balanceAfter)}',
                                amountColor: AppTokens.colorForTxType(
                                  t.type,
                                  amountSign: t.amount.sign,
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
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 交易行显示账户名：用 `ref.watch` 订阅，账户在别处改名后本页自动刷新。
  String _accountNameOf(int accountId) {
    return ref
            .watch(accountsControllerProvider)
            .where((a) => a.id == accountId)
            .firstOrNull
            ?.name ??
        '';
  }

  /// 该笔发生后的余额文案：直接读数据库冗余列 balance_after（二十期余额落库）。
  /// 缺值时显示占位文案，**不猜数字**。
  String _balanceAfterText(int? balanceAfter) =>
      balanceAfter == null ? '余额待重算' : formatFen(balanceAfter);

  /// 当日合计（收入 - 支出）：复用共享口径 [dayGroupTotalText]。
  String _dayTotal(List<TransactionBrief> list) =>
      dayGroupTotalText(list.map((t) => (type: t.type, amount: t.amount)));

  static List<dynamic> _flattenAll(List<dynamic> nodes) {
    final result = <dynamic>[];
    for (final node in nodes) {
      result.add(node);
      result.addAll(_flattenAll(node.children ?? const []));
    }
    return result;
  }
}
