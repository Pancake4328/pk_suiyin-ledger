import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/tag_pill.dart';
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
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      showAppToast(context, '当前没有账本');
      return;
    }
    final amountFen = ((double.tryParse(_amountCtrl.text.trim()) ?? 0) * 100)
        .round();
    if (!_byCategory) {
      _selectedCats.clear();
    }
    if (_byCategory && _selectedCats.isEmpty) {
      showAppToast(context, '请至少选择一个分类');
      return;
    }
    // 三十四期 F1：非循环预算必须显式给出起止日期（旧实现会把"开始日期"丢掉、
    // 并用"结束日期缺省=开始日期"拼出零长度窗口）。
    if (!_recurring) {
      if (_customStart == null || _customEnd == null) {
        showAppToast(context, '非循环预算请选择开始与结束日期');
        return;
      }
      if (_customEnd!.isBefore(_customStart!)) {
        showAppToast(context, '结束日期不能早于开始日期');
        return;
      }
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
          periodStart: _recurring ? null : _customStart,
          endDate: _recurring ? null : _customEnd,
        );
      } else {
        await c.update(
          b.id,
          amount: amountFen,
          period: _period,
          categoryIds: _selectedCats.toList(),
          recurring: _recurring,
          periodStart: _recurring ? null : _customStart,
          endDate: _recurring ? null : _customEnd,
        );
      }
      if (mounted) Navigator.of(context).pop();
      if (mounted) { showAppToast(context, '预算已保存'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = _expenseCats;
    final pathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    return Scaffold(
      appBar: AppBar(title: Text(widget.budget == null ? '新增预算' : '编辑预算')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.gapPage,
            vertical: 16,
          ),
          children: [
            // 覆盖范围
            Text('覆盖范围', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            PillTabs(
              items: const ['全部支出', '按分类'],
              selectedIndex: _byCategory ? 1 : 0,
              onChanged: (i) =>
                  setState(() => _byCategory = i == 1),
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
                    TagPill(
                      label: pathNames[cat.id] ?? cat.name,
                      leading: StoredIcon(cat.icon,
                          size: 14, fallback: AppIcons.fallbackCategory),
                      selected: _selectedCats.contains(cat.id),
                      onTap: () => setState(() {
                        if (_selectedCats.contains(cat.id)) {
                          _selectedCats.remove(cat.id);
                        } else {
                          _selectedCats.add(cat.id);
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
                  labelText: '预算金额（元）'),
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
                    labelText: '周期'),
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
                    child: SoftButton(
                      label: _customStart == null
                          ? '开始日期'
                          : DateFormat('yyyy-MM-dd').format(_customStart!),
                      variant: SoftButtonVariant.secondary,
                      expand: true,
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
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SoftButton(
                      label: _customEnd == null
                          ? '结束日期'
                          : DateFormat('yyyy-MM-dd').format(_customEnd!),
                      variant: SoftButtonVariant.secondary,
                      expand: true,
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
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            SoftButton(
              label: '保存',
              variant: SoftButtonVariant.primary,
              expand: true,
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
