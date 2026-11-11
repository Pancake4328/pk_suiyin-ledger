import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database_provider.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budget_progress_card.dart';
import '../budgets/budget_transactions_screen.dart';
import '../budgets/budgets_controller.dart';
import '../budgets/budgets_management_screen.dart';
import '../budgets/budgets_providers.dart';
import '../goals/goal_progress_card.dart';
import '../goals/goals_controller.dart';
import '../goals/goals_providers.dart';
import '../goals/goal_create_dialog.dart' show GoalCreateDialog;
import '../../shared/report_cache.dart';
import '../../shared/tx_query_service.dart';
import '../../shared/data_revision.dart';
import '../import_export/alipay_import_panel.dart';
import '../import_export/excel_import_panel.dart';
import '../import_export/export_saver.dart';
import '../import_export/export_service.dart';
import '../import_export/import_panel.dart';
import '../import_export/wechat_import_panel.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_providers.dart';
import 'budget_vs_actual_chart.dart';
import 'category_pie_chart.dart';
import 'category_stats_card.dart';
import 'monthly_overview_card.dart';
import 'trend_chart.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/section_card.dart';

/// 简易报表页：当前只展示月度收支总览卡片，后续 M2.2-M2.6 逐步加卡片。
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key, this.initialMonth});

  /// 测试用：固定初始月份（如 `DateTime(2026, 8)`），并关闭"自动跳到最近有流水月"。
  final DateTime? initialMonth;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  /// 预算大卡片内各子卡之间的紧凑间距（原为各自 SectionCard 的 14 边距）。
  static const double _budgetTileGap = 6;

  bool _journalsLoaded = false;
  late DateTime _month = widget.initialMonth != null
      ? DateTime(widget.initialMonth!.year, widget.initialMonth!.month)
      : DateTime.now();
  String _granularity = 'month'; // week / month / year / custom
  DateTime _weekStart = DateTime.now();
  int _year = DateTime.now().year;
  DateTime? _customStart;
  DateTime? _customEnd;
  bool _autoJumpedToRecent = false; // 首次打开跳最近有流水月（一次）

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

  void _ensureJournalsLoaded() {
    if (_journalsLoaded) return;
    _journalsLoaded = true;
    Future(() async {
      await ref.read(journalsControllerProvider.notifier).load();
    });
  }

  void _onImport(String kind) {
    final builder = switch (kind) {
      'alipay' => const AlipayImportPanel(),
      'wechat' => const WechatImportPanel(),
      'excel' => const ExcelImportPanel(),
      _ => const ImportPanel(),
    };
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => builder),
    );
  }

  Future<void> _onExport(String format) async {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      showAppToast(context, '未选择账本，无法导出');
      return;
    }
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final filename = '流水导出_$stamp.$format';
    String content;
    try {
      final service = ExportService(ref.read(databaseProvider));
      content = format == 'json'
          ? await service.exportJson(journalId: journalId)
          : await service.exportCsv(journalId: journalId);
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '导出失败：$e');
      return;
    }
    if (!mounted) return;
    final path = await saveToFile(context, filename, content);
    if (!mounted) return;
    final message = kIsWeb
        ? '已开始下载'
        : (path != null ? '已导出到：$path' : '已取消导出');
    showAppToast(context, message);
  }

  @override
  Widget build(BuildContext context) {
    _ensureJournalsLoaded();
    // 订阅流水变更：新增/编辑/删除后图表需重算。
    // `listen` 只清缓存、不会触发重建；必须再 `watch` 才会重建并重算（否则切回洞察页仍是旧图）。
    ref.watch(transactionsControllerProvider);
    // 四十期 F1：数据变更 → 失效报表二级缓存，避免洞察页显示旧聚合
    ref.listen(dataRevisionProvider, (prev, next) => reportCache.clear());
    ref.listen(transactionsControllerProvider, (prev, next) {
      reportCache.clear();
    });
    final journalController = ref.read(journalsControllerProvider.notifier);
    ref.watch(journalsControllerProvider);
    final journalId = journalController.currentJournalId;

    // 打开时若默认月（当月）无流水，自动跳到最近有流水的月份（仅一次）
    // 测试注入 initialMonth 时不跳，保证断言稳定。
    if (!_autoJumpedToRecent && widget.initialMonth == null) {
      _autoJumpedToRecent = true;
      // 三十七期 F2：只查"最近一条流水的时间"（SQL MAX 级），不再全量读流水判断月份。
      if (journalId != null) {
        final db = ref.read(databaseProvider);
        Future(() async {
          final latest = await TxQueryService.latestDatetime(
            db,
            journalId: journalId,
          );
          if (!mounted || latest == null) return;
          final nowM = DateTime.now();
          final cur = DateTime(nowM.year, nowM.month);
          final target = DateTime(latest.year, latest.month);
          if (!target.isAfter(cur) && _month != target) {
            setState(() => _month = target);
          }
        });
      }
    }

    final now0 = DateTime.now();
    final (curStart, curEnd) = switch (_granularity) {
      'week' => (
          _weekStart,
          _weekStart.add(const Duration(days: 6, hours: 23, minutes: 59)),
        ),
      'month' => (
          DateTime(_month.year, _month.month, 1),
          DateTime(_month.year, _month.month + 1, 1)
              .subtract(const Duration(microseconds: 1)),
        ),
      'year' => (
          DateTime(_year, 1, 1),
          DateTime(_year + 1, 1, 1).subtract(const Duration(microseconds: 1)),
        ),
      _ => (
          _customStart ?? DateTime(now0.year, now0.month, 1),
          _customEnd ??
              DateTime(now0.year, now0.month + 1, 1)
                  .subtract(const Duration(microseconds: 1)),
        ),
    };
    final overviewTitle = switch (_granularity) {
      'week' => '本周收支总览',
      'year' => '年度收支总览',
      'custom' => '区间收支总览',
      _ => '月度收支总览',
    };

    const granularities = ['week', 'month', 'year', 'custom'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('洞察'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.file_upload),
            tooltip: '导入',
            onSelected: _onImport,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'csv', child: Text('导入 CSV')),
              PopupMenuItem(value: 'excel', child: Text('导入 Excel')),
              PopupMenuItem(value: 'alipay', child: Text('导入支付宝账单')),
              PopupMenuItem(value: 'wechat', child: Text('导入微信账单')),
            ],
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.file_download),
            tooltip: '导出',
            onSelected: _onExport,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'csv', child: Text('导出 CSV')),
              PopupMenuItem(value: 'json', child: Text('导出 JSON')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          24 + AppTokens.navFloatingInset,
        ),
        children: [
          PillTabs(
            items: const ['周', '月', '年', '自定义'],
            selectedIndex: granularities.indexOf(_granularity),
            onChanged: (i) => setState(() => _granularity = granularities[i]),
          ),
          const SizedBox(height: 12),
          if (_granularity == 'month')
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_left, size: 20),
                  onPressed: _month.isAfter(DateTime(2020, 1))
                      ? () => setState(
                          () => _month = DateTime(_month.year, _month.month - 1))
                      : null,
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickMonth,
                    child: Center(
                      child: Text(
                        '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_right, size: 20),
                  onPressed: _month.isBefore(
                          DateTime(DateTime.now().year, DateTime.now().month))
                      ? () => setState(
                          () => _month = DateTime(_month.year, _month.month + 1))
                      : null,
                ),
              ],
            )
          else if (_granularity == 'week')
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_left, size: 20),
                  onPressed: () => setState(
                      () => _weekStart = _weekStart.subtract(const Duration(days: 7))),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${DateFormat('MM-dd').format(_weekStart)} ~ ${DateFormat('MM-dd').format(_weekStart.add(const Duration(days: 6)))}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_right, size: 20),
                  onPressed: () => setState(
                      () => _weekStart = _weekStart.add(const Duration(days: 7))),
                ),
              ],
            )
          else if (_granularity == 'year')
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_left, size: 20),
                  onPressed: () => setState(() => _year -= 1),
                ),
                Expanded(
                  child: Center(
                    child: Text('$_year年',
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chevron_right, size: 20),
                  onPressed: () => setState(() => _year += 1),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _customStart ?? now,
                        firstDate: DateTime(2020, 1),
                        lastDate: now,
                      );
                      if (picked != null && mounted) {
                        setState(() => _customStart = picked);
                      }
                    },
                    child: Text(_customStart == null
                        ? '起 ?'
                        : DateFormat('yyyy-MM-dd').format(_customStart!)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _customEnd ?? now,
                        firstDate: DateTime(2020, 1),
                        lastDate: now,
                      );
                      if (picked != null && mounted) {
                        setState(() => _customEnd = picked);
                      }
                    },
                    child: Text(_customEnd == null
                        ? '止 ?'
                        : DateFormat('yyyy-MM-dd').format(_customEnd!)),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          MonthlyOverviewCard(
              journalId: journalId,
              month: _month,
              start: curStart,
              end: curEnd,
              title: overviewTitle),
          const SizedBox(height: 8),
          CategoryPieChart(
              journalId: journalId,
              month: _month,
              start: curStart,
              end: curEnd),
          const SizedBox(height: 8),
          CategoryStatsCard(
            journalId: journalId,
            start: curStart,
            end: curEnd,
          ),
          const SizedBox(height: 8),
          TrendChart(journalId: journalId, start: curStart, end: curEnd),
          const SizedBox(height: 8),
          if (_granularity == 'month') BudgetVsActualChart(journalId: journalId),
          const SizedBox(height: 8),
          // 预算进度（二十七期 F5：整体为一张大卡片，设置入口在卡片标题右侧）
          ..._buildBudgetSection(context),
        ],
      ),
    );
  }

  /// 预算区（二十七期 F5）：**一张大卡片**承载全部预算子卡与「预算设置」入口，
  /// 与上方「一级分类统计」同款 [SectionCard] 形态，视觉成组。
  ///
  /// 展示顺序（二十五期 F3）：复用 [BudgetsController.orderedForDisplay]，
  /// 与预算管理页/主页同一口径——有总预算则其固定第一，无总预算直接按 sort 列出分类预算。
  ///
  /// 消耗口径（二十五期 F1）：逐条按各自覆盖分类及其全部后代、各自周期汇总，
  /// 复用 [BudgetsController.spentThisPeriod]；整体预算（无分类）仍为该周期全部支出。
  ///
  /// 钻取（二十六期 F3）：子卡 [BudgetCard.embedded]，点击进入「预算流水」页。
  List<Widget> _buildBudgetSection(BuildContext context) {
    // 先排序（总预算置首、分类按 sort/id），此处无截断，全部展示。
    final ordered = BudgetsController.orderedForDisplay(
      ref.watch(budgetsControllerProvider),
    );
    final settings = TextButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BudgetsManagementScreen(
            referenceDate: DateTime(_month.year, _month.month, 1),
          ),
        ),
      ),
      icon: const Icon(Icons.tune, size: 18),
      label: const Text('预算设置'),
    );
    if (ordered.isEmpty) {
      return [
        SectionCard(
          title: '预算',
          action: settings,
          child: const Text('暂无预算，可点右上「预算设置」创建'),
        ),
      ];
    }
    final db = ref.read(databaseProvider);
    // 三十五期 F2 / D1=A：预算窗口以**所选月 1 号**为参考点（切月即切窗口）。
    final reference = DateTime(_month.year, _month.month, 1);
    final active = <BudgetBrief>[];
    final ended = <BudgetBrief>[];
    for (final b in ordered) {
      (BudgetsController.windowOf(b, reference: reference).active ? active : ended)
          .add(b);
    }

    Widget tile(BudgetBrief b, {required bool isEnded}) {
      final w = BudgetsController.windowOf(b, reference: reference);
      return FutureBuilder<int>(
        future: BudgetsController.spentThisPeriod(
          db,
          journalId: b.journalId,
          categoryIds: b.categoryIds,
          period: b.period,
          periodStart: w.start,
          periodEnd: w.end,
        ),
        builder: (context, snapshot) {
          final spent = snapshot.data ?? 0;
          return BudgetCard(
            budget: b,
            spent: spent,
            embedded: true,
            ended: isEnded,
            rangeText: w.rangeLabel,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BudgetTransactionsScreen(
                  budget: b,
                  spent: spent,
                  window: w,
                ),
              ),
            ),
          );
        },
      );
    }

    return [
      SectionCard(
        title: '预算',
        action: settings,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (active.isEmpty)
              Text(
                '当前没有进行中的预算',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (var i = 0; i < active.length; i++) ...[
                if (i > 0) const SizedBox(height: _budgetTileGap),
                tile(active[i], isEnded: false),
              ],
            if (ended.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                '历史预算（${ended.length}）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppTokens.textTertiary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < ended.length; i++) ...[
                if (i > 0) const SizedBox(height: _budgetTileGap),
                tile(ended[i], isEnded: true),
              ],
            ],
          ],
        ),
      ),
    ];
  }

  /// 存钱目标进度卡（空态含新建入口）。
  // ignore: unused_element
  List<Widget> _buildGoalSection(BuildContext context) {
    final goals = ref.watch(goalsControllerProvider);
    if (goals.isEmpty) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Expanded(child: Text('暂无目标')),
                FilledButton.tonalIcon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const GoalCreateDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('新建目标'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    final db = ref.read(databaseProvider);
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    return [
      for (final g in goals)
        FutureBuilder<int>(
          future: GoalsController.progress(
            db,
            g.id,
            journalId: g.journalId,
            accountId: g.accountId,
          ),
          builder: (context, snapshot) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_accountNameOf(g.accountId)} · 截止 ${_deadlineOf(g.deadline)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              GoalProgressCard(goal: g, progress: snapshot.data ?? 0),
            ],
          ),
        ),
      if (journalId == null)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const GoalCreateDialog(),
              ),
              icon: const Icon(Icons.add),
              label: const Text('新建目标'),
            ),
          ),
        ),
    ];
  }

  // ignore: unused_element
  String _accountNameOf(int? accountId) {
    if (accountId == null) return '未绑定账户';
    final account = ref
        .read(accountsControllerProvider)
        .where((a) => a.id == accountId)
        .firstOrNull;
    return account?.name ?? '未知账户';
  }

  // ignore: unused_element
  String _deadlineOf(DateTime? deadline) {
    if (deadline == null) return '未设';
    return DateFormat('yyyy-MM-dd').format(deadline);
  }
}