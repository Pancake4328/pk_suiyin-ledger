import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import 'budget_edit_screen.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';

String _periodLabel(BudgetPeriod period) => switch (period) {
      BudgetPeriod.month => '月',
      BudgetPeriod.quarter => '季',
      BudgetPeriod.year => '年',
    };

String _budgetSubtitle(BudgetBrief b) {
  final detailNotes = [
    if (!b.recurring)
      '至 ${b.endDate == null ? '?' : b.endDate!.toString().substring(0, 10)}',
    if (!b.isOverall) '覆盖${b.categoryIds.length}个分类',
  ];
  return [
    '${_periodLabel(b.period)} · ${formatFen(b.amount)}',
    if (detailNotes.isNotEmpty) detailNotes.join(' · '),
  ].join(' · ');
}

/// 预算管理页：列表（范围/周期/额度）+ 新建/编辑/删除。
class BudgetsManagementScreen extends ConsumerWidget {
  const BudgetsManagementScreen({super.key});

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
    final budgets = ref.watch(budgetsControllerProvider);
    final ordered = BudgetsController.orderedForDisplay(budgets);
    final overall = ordered.where((b) => b.isOverall).toList();
    final category = ordered.where((b) => !b.isOverall).toList();
    final controller = ref.read(budgetsControllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('预算管理')),
      body: ReorderableListView.builder(
        // 长按 ≡ 手柄拖拽（与分类管理一致）；整体预算不放列表项、固定第一。
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          12,
        ),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 三十一期 F4（D7=A）：每条预算一张卡片承载其信息（周期/额度/覆盖）。
            if (overall.isNotEmpty) const _GroupLabel('整体预算'),
            for (final b in overall)
              _budgetCard(context, ref, b, draggable: false),
            if (category.isNotEmpty) const _GroupLabel('分类预算'),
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
        itemCount: category.length,
        itemBuilder: (context, index) {
          final b = category[index];
          return _budgetCard(
            context,
            ref,
            b,
            draggable: true,
            dragIndex: index,
          );
        },
        // 整体预算不在可拖拽项中，故不会出现「拖到总预算上方」；
        // 越界索引一律夹取到合法区间，不产生错误数据。
        onReorderItem: (oldIndex, newIndex) {
          final ids = category.map((b) => b.id).toList();
          controller.reorder(
            BudgetsController.moveCategoryOrder(ids, oldIndex, newIndex),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const BudgetEditScreen(),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('新建预算'),
      ),
    );
  }

  /// 单条预算卡片（三十一期 F4 / D7=A）：外层 [SectionCard] 承载，
  /// 内嵌既有预算行；整体预算不显示拖拽手柄。
  Widget _budgetCard(
    BuildContext context,
    WidgetRef ref,
    BudgetBrief b, {
    required bool draggable,
    int? dragIndex,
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
      ),
    );
  }

  /// 单条预算行；[draggable] 为 true 时显示长按拖拽手柄（整体预算不显示）。
  Widget _budgetTile(
    BuildContext context,
    WidgetRef ref,
    BudgetBrief b, {
    required bool draggable,
    int? dragIndex,
  }) {
    return SoftListTile(
      title: b.categoryName,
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
