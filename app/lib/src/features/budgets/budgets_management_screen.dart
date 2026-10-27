import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import 'budget_edit_screen.dart';
import '../journals/journals_providers.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';

String _periodLabel(BudgetPeriod period) => period.label;

String _budgetSubtitle(BudgetBrief b) {
  final w = BudgetsController.windowOf(b);
  // 三十五期 F4：副标题去掉与分组重复的周期字样，优先显示「金额 · 实际区间 · 覆盖」，
  // 保证周/日预算的区间不被截断。
  final parts = <String>[
    formatFen(b.amount),
    if (b.recurring)
      '区间 ${w.rangeLabel}'
    else
      '一次性 · 至 ${b.endDate == null ? '?' : _shortDate(b.endDate!)}',
    if (!b.isOverall) '覆盖${b.categoryIds.length}类',
  ];
  return parts.join(' · ');
}

String _shortDate(DateTime d) => '${d.month}/${d.day}';

/// 预算管理页（三十四期 F7）：**按周期分组**（月 → 季 → 年）+ **组内拖拽排序**，
/// 已结束的非循环预算统一归入「历史预算」（D2=C）。
///
/// 排序持久化口径：`sort = 分组基址 + 组内序号`（[BudgetsController.sortBaseFor]），
/// 单列 sort 同时表达"组内顺序"与"分组先后"，不升 schema；洞察页沿用同一 sort 口径。
class BudgetsManagementScreen extends ConsumerWidget {
  const BudgetsManagementScreen({super.key, this.referenceDate});

  /// 三十五期 F3：从洞察页/账单页进入时带上所选月，新建预算的锚点落在该月。
  final DateTime? referenceDate;

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref, int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除预算'),
        content: const Text('确定删除该预算？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(budgetsControllerProvider.notifier).delete(id);
      if (context.mounted) { showAppToast(context, '预算已删除'); }
    } on StateError catch (e) {
      if (context.mounted) { showAppToast(context, e.message); }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 三十六期 F3：账本切换后自动刷新预算（避免"已打开本页仍显示旧账本"）。
    ref.listen(journalsControllerProvider, (prev, next) {
      ref.read(budgetsControllerProvider.notifier).load();
    });
    final journalName = ref
        .watch(journalsControllerProvider)
        .where((j) => j.id ==
            ref.read(journalsControllerProvider.notifier).currentJournalId)
        .map((j) => j.name)
        .firstOrNull;
    final budgets = ref.watch(budgetsControllerProvider);
    final ordered = BudgetsController.orderedForDisplay(budgets);
    final overall = ordered.where((b) => b.isOverall).toList();
    final controller = ref.read(budgetsControllerProvider.notifier);

    final now = DateTime.now();
    final active = ordered
        .where((b) => !b.isOverall && BudgetsController.isActiveNow(b, now: now))
        .toList();
    final ended = ordered
        .where((b) => !b.isOverall && !BudgetsController.isActiveNow(b, now: now))
        .toList();
    final grouped = BudgetsController.groupedByPeriod(active);

    // 扁平化行：组标题（不可拖） + 预算卡（可拖，仅组内）。
    final rows = <Object>[
      for (final entry in grouped.entries) ...[
        _GroupRow('分类预算 · ${_periodLabel(entry.key)}'),
        ...entry.value,
      ],
      if (ended.isNotEmpty) ...[
        _GroupRow('历史预算（${ended.length}）'),
        ...ended,
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(journalName == null ? '预算管理' : '预算管理 · $journalName'),
      ),
      body: ReorderableListView.builder(
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          96,
        ),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (overall.isNotEmpty) const _GroupLabel('整体预算'),
            for (final b in overall)
              _budgetCard(context, ref, b, draggable: false),
            if (budgets.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: Center(
                  child: EmptyState(
                    icon: Icons.savings_outlined,
                    title: '暂无预算',
                  ),
                ),
              ),
          ],
        ),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          if (row is _GroupRow) {
            return Padding(
              key: ValueKey<String>('group-${row.text}-$index'),
              padding: const EdgeInsets.only(top: 6),
              child: _GroupLabel(row.text),
            );
          }
          final b = row as BudgetBrief;
          final isActive = BudgetsController.isActiveNow(b, now: now);
          return _budgetCard(
            context,
            ref,
            b,
            draggable: isActive,
            dragIndex: index,
            ended: !isActive,
          );
        },
        onReorderItem: (oldIndex, newIndex) {
          if (oldIndex < 0 || oldIndex >= rows.length) return;
          final moved = rows[oldIndex];
          if (moved is! BudgetBrief) return; // 组标题不可拖
          final period = moved.period;
          final groupIndices = <int>[
            for (var i = 0; i < rows.length; i++)
              if (rows[i] is BudgetBrief &&
                  (rows[i] as BudgetBrief).period == period &&
                  BudgetsController.isActiveNow(rows[i] as BudgetBrief, now: now))
                i,
          ];
          if (groupIndices.isEmpty) return;
          final first = groupIndices.first;
          final last = groupIndices.last;
          // 只允许在本组范围内落位（跨组拖动视为无效，视觉上会回弹）。
          final target = newIndex.clamp(first, last + 1);
          final ids = [
            for (final i in groupIndices)
              (rows[i] as BudgetBrief).id,
          ];
          final localOld = groupIndices.indexOf(oldIndex);
          final localNew = target - first;
          if (localOld < 0 || localNew == localOld) return;
          controller.reorderWithinPeriod(
            BudgetsController.moveCategoryOrder(ids, localOld, localNew),
            period,
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BudgetEditScreen(referenceDate: referenceDate),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('新建预算'),
      ),
    );
  }

  /// 单条预算卡片（三十一期 F4 / D7=A）：外层 [SectionCard] 承载，内嵌既有预算行。
  Widget _budgetCard(
    BuildContext context,
    WidgetRef ref,
    BudgetBrief b, {
    required bool draggable,
    int? dragIndex,
    bool ended = false,
  }) {
    return SectionCard(
      key: ValueKey<int>(b.id),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
      child: _budgetTile(
        context,
        ref,
        b,
        draggable: draggable,
        dragIndex: dragIndex,
        ended: ended,
      ),
    );
  }

  /// 单条预算行；[draggable] 为 true 时显示长按拖拽手柄。
  Widget _budgetTile(
    BuildContext context,
    WidgetRef ref,
    BudgetBrief b, {
    required bool draggable,
    int? dragIndex,
    bool ended = false,
  }) {
    return SoftListTile(
      title: ended ? '${b.categoryName}（已结束）' : b.categoryName,
      subtitle: _budgetSubtitle(b),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BudgetEditScreen(budget: b),
              ),
            ),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, ref, b.id),
          ),
          if (draggable)
            ReorderableDragStartListener(
              index: dragIndex!,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2),
                child: Icon(Icons.drag_handle, size: 20),
              ),
            ),
        ],
      ),
    );
  }
}

/// 可拖拽列表里的"组标题行"标记（不参与拖拽）。
class _GroupRow {
  const _GroupRow(this.text);
  final String text;
}

/// 预算管理内的分组小标题（「整体预算 / 分类预算」），沿用分组标题令牌。
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppTokens.fontGroupTitle,
          fontWeight: FontWeight.w600,
          color: AppTokens.textSecondary,
        ),
      ),
    );
  }
}
