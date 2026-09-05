import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import 'budget_edit_screen.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';

String _periodLabel(BudgetPeriod period) => switch (period) {
      BudgetPeriod.month => '月',
      BudgetPeriod.quarter => '季',
      BudgetPeriod.year => '年',
    };

/// 预算管理页：列表（范围/周期/额度）+ 新建/编辑/删除。
class BudgetsManagementScreen extends ConsumerWidget {
  const BudgetsManagementScreen({super.key});

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref, int id) async {
    final messenger = ScaffoldMessenger.of(context);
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
      messenger.showSnackBar(const SnackBar(content: Text('预算已删除')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = ref.watch(budgetsControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('预算管理')),
      body: budgets.isEmpty
          ? const Center(child: Text('暂无预算'))
          : ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: budgets.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final b = budgets[index];
                final detailNotes = [
                  if (!b.recurring)
                    '至 ${b.endDate == null ? '?' : b.endDate!.toString().substring(0, 10)}',
                  if (!b.isOverall) '覆盖${b.categoryIds.length}个分类',
                ];
                return ListTile(
                  title: Text(b.categoryName),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                          '${_periodLabel(b.period)} · ${formatFen(b.amount)}'),
                      if (detailNotes.isNotEmpty)
                        Text(
                          detailNotes.join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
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
                    ],
                  ),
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
}
