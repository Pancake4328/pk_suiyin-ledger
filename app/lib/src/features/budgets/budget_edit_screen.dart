import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/tag_pill.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import 'budgets_controller.dart';
import 'budgets_providers.dart';

/// 预算编辑二级页（七期 S3 → **三十五期 F3 重做**）。
///
/// 交互结构：
/// - 覆盖范围（全部支出 / 按分类多选共享）
/// - 预算金额
/// - **循环预算**（开）：循环粒度 日 / 周 / 月 / 季 / 年 + 起始规则（周几 / 每月第几天 / 起始月日）
///   + 生效起始日期 + 「本期 / 下一期」预览
/// - **一次性预算**（关）：自定义起止日期（年月日，结束含当天）
///
/// 关键约定（"日期不能乱"）：
/// 1. 从某月上下文进入时（洞察页切到 8 月再新建），默认锚点**落在该月**（[referenceDate]）；
/// 2. 锚点 = 规则日按 [BudgetsController.anchorInMonth] 求得，且窗口永不早于锚点；
/// 3. 保存前用「本期 / 下一期」预览做二次校验。
class BudgetEditScreen extends ConsumerStatefulWidget {
  const BudgetEditScreen({super.key, this.budget, this.referenceDate});

  /// 空=新增；非空=编辑该预算。
  final BudgetBrief? budget;

  /// 新增时的页面上下文（洞察页/账单页所选月）。为空 → 今天。
  final DateTime? referenceDate;

  @override
  ConsumerState<BudgetEditScreen> createState() => _BudgetEditScreenState();
}

class _BudgetEditScreenState extends ConsumerState<BudgetEditScreen> {
  static const List<int> _monthDays = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31];
  static const List<String> _weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  late bool _byCategory;
  final Set<int> _selectedCats = {};
  late bool _recurring;
  BudgetPeriod _period = BudgetPeriod.month;
  int _dayOfMonth = 1;
  int _weekday = DateTime.monday;
  int _startMonth = 1;
  DateTime? _customStart;
  DateTime? _customEnd;
  bool _saving = false;

  /// 新增时的上下文参考日（月上下文 → 该月 1 号；否则今天）。
  late DateTime _contextRef;

  /// 编辑时是否动过"循环规则"（粒度/周几/第几天/起始月）。
  /// 没动 → 原锚点原样保留（改金额等操作绝不挪锚点）。
  bool _ruleTouched = false;

  @override
  void initState() {
    super.initState();
    final b = widget.budget;
    _byCategory = b != null && !b.isOverall;
    _selectedCats.addAll(b?.categoryIds ?? const []);
    _recurring = b?.recurring ?? true;
    _period = b?.period ?? BudgetPeriod.month;
    _customStart = b?.recurring == false ? b?.periodStart : null;
    _customEnd = b?.endDate;
    if (b != null) {
      _amountCtrl.text =
          (b.amount / 100).toStringAsFixed(b.amount % 100 == 0 ? 0 : 2);
      // 由既有锚点反推起始规则，保证"再次打开 = 原样"
      if (b.recurring) {
        final a = b.periodStart;
        switch (b.period) {
          case BudgetPeriod.week:
            _weekday = a.weekday;
          case BudgetPeriod.month:
            _dayOfMonth = a.day;
          case BudgetPeriod.quarter:
          case BudgetPeriod.year:
            _startMonth = a.month;
            _dayOfMonth = a.day;
          case BudgetPeriod.day:
            break;
        }
      }
    }
    final ref = widget.referenceDate ?? DateTime.now();
    _contextRef = DateTime(ref.year, ref.month, 1);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  /// 保存/校验使用的周期：一次性预算固定按"月"参与唯一性口径。
  BudgetPeriod get _effectivePeriod =>
      _recurring ? _period : BudgetPeriod.month;

  /// 同周期已被其它分类预算占用的分类（灰显不可选；编辑时排除自身）。
  Set<int> _occupiedCats(List<BudgetBrief> budgets) =>
      BudgetsController.occupiedCategoryIds(
        budgets,
        period: _effectivePeriod,
        excludeBudgetId: widget.budget?.id,
      );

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

  /// 由当前规则算出的锚点（新增：落在上下文月内；编辑：落在原锚点所在月）。
  DateTime get _anchor {
    if (!_recurring) {
      return _customStart ?? _contextRef;
    }
    final usedDay = switch (_period) {
      BudgetPeriod.week => null,
      _ => _dayOfMonth,
    };
    final usedMonth = switch (_period) {
      BudgetPeriod.quarter || BudgetPeriod.year => _startMonth,
      _ => null,
    };
    final usedWeekday = _period == BudgetPeriod.week ? _weekday : null;
    if (widget.budget != null) {
      final b = widget.budget!;
      // 编辑：没动规则 → 原锚点原样；动了规则 → 在**原锚点所在月内**按新规则重算
      if (!_ruleTouched) {
        return DateTime(b.periodStart.year, b.periodStart.month, b.periodStart.day);
      }
      return BudgetsController.anchorInMonth(
        _period,
        DateTime(b.periodStart.year, b.periodStart.month, 1),
        dayOfMonth: usedDay,
        weekday: usedWeekday,
        startMonth: usedMonth,
      );
    }
    return BudgetsController.anchorInMonth(
      _period,
      _contextRef,
      dayOfMonth: usedDay,
      weekday: usedWeekday,
      startMonth: usedMonth,
    );
  }

  /// 预览用窗口（本期：包含上下文参考日、且不早于锚点）。
  BudgetsControllerWindowPreview get _preview {
    final anchor = _anchor;
    final period = _recurring ? _period : BudgetPeriod.month;
    final at = _recurring ? _contextRef : anchor;
    final rolled = at.isBefore(anchor)
        ? anchor
        : BudgetsController.windowStartAt(period, anchor, at);
    final start = rolled.isBefore(anchor) ? anchor : rolled;
    final end = BudgetsController.advanceAnchor(period, start, 1);
    final nextEnd = BudgetsController.advanceAnchor(period, end, 1);
    return BudgetsControllerWindowPreview(
      start: start,
      end: end,
      nextStart: end,
      nextEnd: nextEnd,
    );
  }

  String _fmt(DateTime d, {bool withYear = true}) => withYear
      ? DateFormat('yyyy-MM-dd').format(d)
      : DateFormat('M/d').format(d);

  String _periodHint() => switch (_period) {
        BudgetPeriod.day => '每天都生成一段（按天累计）',
        BudgetPeriod.week => '每周从${_weekdayLabels[_weekday - 1]}开始',
        BudgetPeriod.month => '每月 ${_dayOfMonth == 31 ? '最后一天' : '$_dayOfMonth 号'}开始',
        BudgetPeriod.quarter => '每季从 $_startMonth 月 ${_dayOfMonth == 31 ? '最后一天' : '$_dayOfMonth 号'}开始',
        BudgetPeriod.year => '每年从 $_startMonth 月 ${_dayOfMonth == 31 ? '最后一天' : '$_dayOfMonth 号'}开始',
      };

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
    if (_byCategory) {
      final occupied = _occupiedCats(ref.read(budgetsControllerProvider));
      final conflicts = _selectedCats.where(occupied.contains).toList();
      if (conflicts.isNotEmpty) {
        final name = ref
            .read(budgetsControllerProvider)
            .where((b) => b.categoryIds.any(conflicts.contains))
            .first
            .categoryName;
        showAppToast(context, '所选分类已被「$name」预算占用，请先取消');
        return;
      }
    }
    if (!_recurring) {
      if (_customStart == null || _customEnd == null) {
        showAppToast(context, '一次性预算请选择开始与结束日期');
        return;
      }
      if (_customEnd!.isBefore(_customStart!)) {
        showAppToast(context, '结束日期不能早于开始日期');
        return;
      }
    }
    final anchor = _anchor;
    setState(() => _saving = true);
    try {
      final c = ref.read(budgetsControllerProvider.notifier);
      final b = widget.budget;
      if (b == null) {
        await c.create(
          journalId: journalId,
          categoryIds: _selectedCats.toList(),
          period: _recurring ? _period : BudgetPeriod.month,
          amount: amountFen,
          recurring: _recurring,
          periodStart: anchor,
          endDate: _recurring ? null : _customEnd,
        );
      } else {
        await c.update(
          b.id,
          amount: amountFen,
          period: _recurring ? _period : BudgetPeriod.month,
          categoryIds: _selectedCats.toList(),
          recurring: _recurring,
          periodStart: anchor,
          endDate: _recurring ? null : _customEnd,
        );
      }
      if (mounted) Navigator.of(context).pop();
      if (mounted) {
        showAppToast(context, '预算已保存');
      }
    } on StateError catch (e) {
      if (mounted) {
        showAppToast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate({
    required DateTime initial,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final cats = _expenseCats;
    final pathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final occupied = _occupiedCats(ref.watch(budgetsControllerProvider));
    final preview = _preview;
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
            Text('覆盖范围', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            PillTabs(
              items: const ['全部支出', '按分类'],
              selectedIndex: _byCategory ? 1 : 0,
              onChanged: (i) => setState(() => _byCategory = i == 1),
            ),
            const SizedBox(height: 12),
            if (_byCategory) ...[
              Text('选择分类（可多选，多分类共享此预算额度）',
                  style: Theme.of(context).textTheme.bodySmall),
              if (occupied.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '灰色分类已被同周期的其它预算占用，不能重复添加'
                  '（${occupied.length} 个）',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppTokens.textTertiary,
                      ),
                ),
              ],
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in cats)
                    Builder(builder: (context) {
                      final isOccupied = occupied.contains(cat.id) &&
                          !_selectedCats.contains(cat.id);
                      return TagPill(
                        label: pathNames[cat.id] ?? cat.name,
                        leading: StoredIcon(cat.icon,
                            size: 14, fallback: AppIcons.fallbackCategory),
                        selected: _selectedCats.contains(cat.id),
                        enabled: !isOccupied,
                        onTap: isOccupied
                            ? null
                            : () => setState(() {
                                  if (_selectedCats.contains(cat.id)) {
                                    _selectedCats.remove(cat.id);
                                  } else {
                                    _selectedCats.add(cat.id);
                                  }
                                }),
                      );
                    }),
                ],
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '预算金额（元）'),
              validator: (v) {
                final x = double.tryParse((v ?? '').trim());
                if (x == null || x <= 0) return '请输入有效金额';
                return null;
              },
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('循环预算'),
              subtitle: Text(_recurring
                  ? '按粒度自动延续，${_periodHint()}'
                  : '一次性：自定义起止区间（结束日含当天）'),
              value: _recurring,
              onChanged: (v) => setState(() => _recurring = v),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 4),
            if (_recurring) ..._recurringForm() else ..._oneOffForm(),
            const SizedBox(height: 16),
            _previewCard(preview),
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

  List<Widget> _recurringForm() {
    return [
      const SizedBox(height: 4),
      Text('循环粒度', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (final p in BudgetPeriod.values)
            ChoiceChip(
              label: Text(p.label),
              selected: _period == p,
              onSelected: (_) => setState(() {
                _period = p;
                _ruleTouched = true;
              }),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_period == BudgetPeriod.week) ...[
        Text('每周从哪天开始', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (var wd = 1; wd <= 7; wd++)
              ChoiceChip(
                label: Text(_weekdayLabels[wd - 1]),
                selected: _weekday == wd,
                onSelected: (_) => setState(() {
                  _weekday = wd;
                  _ruleTouched = true;
                }),
              ),
          ],
        ),
      ] else if (_period == BudgetPeriod.month) ...[
        _dayPicker('每月第几天')
      ] else if (_period == BudgetPeriod.quarter ||
          _period == BudgetPeriod.year) ...[
        _monthPicker(),
        const SizedBox(height: 10),
        _dayPicker('起始日'),
      ] else if (_period == BudgetPeriod.day) ...[
        Text('每天一段，从下方预览的起始日算起',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    ];
  }

  Future<void> _pickDayOfMonth() async {
    final picked = await showSoftPickerSheet<int>(
      context: context,
      title: '每月第几天开始',
      current: _dayOfMonth,
      options: [
        for (final d in _monthDays)
          SoftPickerOption(
            value: d,
            label: d == 31 ? '31（每月最后一天）' : '$d 号',
            subtitle: d == 31 ? '2 月取 28/29，4 月取 30' : null,
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _dayOfMonth = picked;
        _ruleTouched = true;
      });
    }
  }

  Widget _dayPicker(String label) {
    return PickerRow(
      label: label,
      icon: Icons.event_repeat,
      boxed: true,
      value: _dayOfMonth == 31 ? '31（月末）' : '$_dayOfMonth 号',
      onTap: _pickDayOfMonth,
    );
  }

  Future<void> _pickStartMonth() async {
    final picked = await showSoftPickerSheet<int>(
      context: context,
      title: '起始月',
      current: _startMonth,
      options: [
        for (var m = 1; m <= 12; m++)
          SoftPickerOption(value: m, label: '$m 月'),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _startMonth = picked;
        _ruleTouched = true;
      });
    }
  }

  Widget _monthPicker() {
    return PickerRow(
      label: '起始月',
      icon: Icons.calendar_month_outlined,
      boxed: true,
      value: '$_startMonth 月',
      onTap: _pickStartMonth,
    );
  }

  List<Widget> _oneOffForm() {
    return [
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: SoftButton(
              label: _customStart == null
                  ? '开始日期'
                  : _fmt(_customStart!),
              variant: SoftButtonVariant.secondary,
              expand: true,
              onPressed: () => _pickDate(
                initial: _customStart ?? _contextRef,
                onPicked: (d) => setState(() => _customStart = d),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SoftButton(
              label:
                  _customEnd == null ? '结束日期' : _fmt(_customEnd!),
              variant: SoftButtonVariant.secondary,
              expand: true,
              onPressed: () => _pickDate(
                initial: _customEnd ?? _customStart ?? _contextRef,
                onPicked: (d) => setState(() => _customEnd = d),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text('结束日期当天计入本期',
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  Widget _previewCard(BudgetsControllerWindowPreview preview) {
    final sameYear = preview.start.year == preview.end.year;
    final nextSameYear = preview.nextStart.year == preview.nextEnd.year;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTokens.surfaceSunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _recurring
                ? '本期 ${_fmt(preview.start)} ~ ${_fmt(preview.end.subtract(const Duration(days: 1)))}'
                : '区间 ${_fmt(preview.start)} ~ ${_fmt(preview.end.subtract(const Duration(days: 1)))}（结束含当天）',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (_recurring) ...[
            const SizedBox(height: 4),
            Text(
              '下一期 ${_fmt(preview.nextStart, withYear: !nextSameYear || !sameYear)} ~ '
              '${_fmt(preview.nextEnd.subtract(const Duration(days: 1)))}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// 表单预览用的窗口（本期 / 下一期），纯展示，不落库。
class BudgetsControllerWindowPreview {
  const BudgetsControllerWindowPreview({
    required this.start,
    required this.end,
    required this.nextStart,
    required this.nextEnd,
  });

  final DateTime start;
  final DateTime end;
  final DateTime nextStart;
  final DateTime nextEnd;
}
