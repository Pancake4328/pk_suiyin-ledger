import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/amount_format.dart';
import '../journals/journals_providers.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';

const _budgetPeriods = [
  BudgetPeriod.month,
  BudgetPeriod.quarter,
  BudgetPeriod.year,
];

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
                return ListTile(
                  title: Text(b.categoryName),
                  subtitle: Text('${_periodLabel(b.period)} · ${formatFen(b.amount)}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => BudgetEditDialog(budget: b),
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
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const BudgetEditDialog(),
        ),
        icon: const Icon(Icons.add),
        label: const Text('新建预算'),
      ),
    );
  }
}

/// 预算编辑对话框：新建（范围/周期/额度）与编辑（预填；范围/周期/额度均可改）。
class BudgetEditDialog extends ConsumerStatefulWidget {
  const BudgetEditDialog({super.key, this.budget});

  final BudgetBrief? budget;

  @override
  ConsumerState<BudgetEditDialog> createState() => _BudgetEditDialogState();
}

class _BudgetEditDialogState extends ConsumerState<BudgetEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final bool _isEdit;
  late final TextEditingController _amountCtrl;
  late BudgetPeriod _period;
  // 0 = 账本整体（null categoryId）。
  int _categoryId = 0;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.budget != null;
    _amountCtrl = TextEditingController(
      text: widget.budget == null ? '' : (_amountYuan(widget.budget!.amount)),
    );
    _period = widget.budget?.period ?? BudgetPeriod.month;
    _categoryId = widget.budget?.categoryIds.length == 1
        ? widget.budget!.categoryIds.first
        : 0;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  String _amountYuan(int fen) {
    final yuan = fen / 100;
    if (yuan % 1 == 0) return yuan.toStringAsFixed(0);
    return yuan.toString();
  }

  int? _parseYuanToFen(String text) {
    final value = double.tryParse(text.trim());
    if (value == null) return null;
    return (value * 100).round();
  }

  List<Category> _expenseCategories() {
    final nodes = ref.watch(categoriesControllerProvider);
    return [
      for (final node in nodes)
        ..._allOf(node).where((c) => c.type == 'expense'),
    ];
  }

  List<Category> _allOf(CategoryNode node) => [
        node.category,
        ...node.children.expand((c) => _allOf(c)),
      ];

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(budgetsControllerProvider.notifier);
    final categoryIds =
        _categoryId == 0 ? const <int>[] : <int>[_categoryId];
    setState(() => _submitting = true);
    try {
      if (_isEdit) {
        await notifier.update(
          widget.budget!.id,
          amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
          period: _period,
          categoryIds: categoryIds,
        );
      } else {
        final journalId =
            ref.read(journalsControllerProvider.notifier).currentJournalId;
        if (journalId == null) {
          messenger.showSnackBar(const SnackBar(content: Text('当前没有账本')));
          return;
        }
        await notifier.create(
          journalId: journalId,
          categoryIds: categoryIds,
          period: _period,
          amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
        );
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(
          SnackBar(content: Text(_isEdit ? '预算已更新' : '预算已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _expenseCategories();
    return AlertDialog(
      title: Text(_isEdit ? '编辑预算' : '新建预算'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _categoryId,
                decoration: const InputDecoration(
                    labelText: '分类范围', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('账本整体')),
                  for (final c in categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _categoryId = v ?? 0),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<BudgetPeriod>(
                initialValue: _period,
                decoration: const InputDecoration(
                    labelText: '周期', border: OutlineInputBorder()),
                items: [
                  for (final p in _budgetPeriods)
                    DropdownMenuItem(value: p, child: Text(_periodLabel(p))),
                ],
                onChanged: (v) => setState(() => _period = v ?? BudgetPeriod.month),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: '额度（元）', border: OutlineInputBorder()),
                validator: (value) {
                  final fen = _parseYuanToFen(value ?? '');
                  if (fen == null) return '请输入有效金额';
                  if (fen <= 0) return '额度必须大于0';
                  if (fen > 999999999) return '额度过大';
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('保存'),
        ),
      ],
    );
  }
}