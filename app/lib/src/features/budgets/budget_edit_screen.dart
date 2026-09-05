import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';

/// 预算编辑二级页（七期 S3）：覆盖范围（全部支出/按分类多选共享）+ 金额 + 循环开关
/// （循环=每周期存在；不循环=选周期并给自定义起止或截止日期）。
class BudgetEditScreen extends ConsumerStatefulWidget {
  const BudgetEditScreen({super.key, this.budget});

  /// 空=新增；非空=编辑该预算。
  final BudgetBrief? budget;

  @override
  ConsumerState<BudgetEditScreen> createState() => _BudgetEditScreenState();
}

class _BudgetEditScreenState extends ConsumerState<BudgetEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  late bool _byCategory;
  final Set<int> _selectedCats = {};
  late bool _recurring;
  BudgetPeriod _period = BudgetPeriod.month;
  DateTime? _customStart;
  DateTime? _customEnd;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final b = widget.budget;
    _byCategory = b != null && !b.isOverall;
    _selectedCats.addAll(b?.categoryIds ?? const []);
    _recurring = b?.recurring ?? true;
    _period = b?.period ?? BudgetPeriod.month;
    _customStart = null;
    _customEnd = b?.endDate;
    if (b != null) {
      _amountCtrl.text = (b.amount / 100).toStringAsFixed(b.amount % 100 == 0 ? 0 : 2);
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  /// 该账本支出分类（平铺去父级两层级——只取叶子/全部平铺由 UI 多选）。
  List<Category> get _expenseCats {
    final nodes = ref.watch(categoriesControllerProvider);
    final all = <Category>[];
    void walk(dynamic node) {
      if (node.category.type == 'expense') all.add(node.category);
      for (final c in (node.children as List? ?? const [])) {
        walk(c);
      }
    }

    for (final n in nodes) {
      walk(n);
    }
    return all;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      messenger.showSnackBar(const SnackBar(content: Text('当前没有账本')));
      return;
    }
    final amountFen = ((double.tryParse(_amountCtrl.text.trim()) ?? 0) * 100)
        .round();
    if (!_byCategory) {
      _selectedCats.clear();
    }
    if (_byCategory && _selectedCats.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('请至少选择一个分类')));
      return;
    }
    setState(() => _saving = true);
    try {
      final c = ref.read(budgetsControllerProvider.notifier);
      final b = widget.budget;
      if (b == null) {
        await c.create(
          journalId: journalId,
          categoryIds: _selectedCats.toList(),
          period: _period,
          amount: amountFen,
          recurring: _recurring,
          endDate: _recurring ? null : (_customEnd ?? _customStart),
        );
      } else {
        await c.update(
          b.id,
          amount: amountFen,
          period: _period,
          categoryIds: _selectedCats.toList(),
          recurring: _recurring,
          endDate: _recurring ? null : (_customEnd ?? _customStart),
        );
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('预算已保存')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = _expenseCats;
    return Scaffold(
      appBar: AppBar(title: Text(widget.budget == null ? '新增预算' : '编辑预算')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 覆盖范围
            Text('覆盖范围', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('全部支出')),
                ButtonSegment(value: true, label: Text('按分类')),
              ],
              selected: {_byCategory},
              onSelectionChanged: (s) => setState(() => _byCategory = s.first),
            ),
            const SizedBox(height: 12),
            if (_byCategory) ...[
              Text('选择分类（可多选，多分类共享此预算额度）',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in cats)
                    FilterChip(
                      label: Text('${cat.icon} ${cat.name}'),
                      selected: _selectedCats.contains(cat.id),
                      onSelected: (sel) => setState(() {
                        if (sel) {
                          _selectedCats.add(cat.id);
                        } else {
                          _selectedCats.remove(cat.id);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: '预算金额（元）', border: OutlineInputBorder()),
              validator: (v) {
                final x = double.tryParse((v ?? '').trim());
                if (x == null || x <= 0) return '请输入有效金额';
                return null;
              },
            ),
            const SizedBox(height: 16),
            // 循环
            SwitchListTile(
              title: const Text('每月循环'),
              subtitle: const Text('开启=每月自动存在；关闭=仅一次/自定义区间'),
              value: _recurring,
              onChanged: (v) => setState(() => _recurring = v),
              contentPadding: EdgeInsets.zero,
            ),
            if (!_recurring) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<BudgetPeriod>(
                initialValue: _period,
                decoration: const InputDecoration(
                    labelText: '周期', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: BudgetPeriod.month, child: Text('月')),
                  DropdownMenuItem(value: BudgetPeriod.quarter, child: Text('季')),
                  DropdownMenuItem(value: BudgetPeriod.year, child: Text('年')),
                ],
                onChanged: (v) => setState(() => _period = v ?? BudgetPeriod.month),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _customStart ?? now,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (picked != null && mounted) {
                          setState(() => _customStart = picked);
                        }
                      },
                      child: Text(_customStart == null
                          ? '开始日期'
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
                          firstDate: DateTime(2020),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (picked != null && mounted) {
                          setState(() => _customEnd = picked);
                        }
                      },
                      child: Text(_customEnd == null
                          ? '结束日期'
                          : DateFormat('yyyy-MM-dd').format(_customEnd!)),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}
