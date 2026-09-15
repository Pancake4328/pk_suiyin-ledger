import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../accounts/accounts_controller.dart';
import '../../shared/app_theme.dart';
import '../../shared/back_exit_guard.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../shared/ui/tag_pill.dart';
import 'attachment_store.dart';
import 'transactions_providers.dart';

int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 记账页（三步向导 + 转账）：① 选类型（支出/收入/转账——调账入口在资产页）→ ② 选分类（转账跳过）→ ③ 填单保存。
class QuickEntryScreen extends ConsumerStatefulWidget {
  const QuickEntryScreen({super.key, this.initialType});

  /// 预设类型（资产页调账入口传 'adjust'——直达表单）。
  final String? initialType;

  @override
  ConsumerState<QuickEntryScreen> createState() => _QuickEntryScreenState();
}

class _QuickEntryScreenState extends ConsumerState<QuickEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _type;
  int? _accountId;
  int? _fromAccountId;
  int? _toAccountId;
  int? _categoryId;
  bool _submitting = false;
  final _selectedTagIds = <int>{};
  DateTime _selectedDate = DateTime.now();
  final _pendingAttachments = <AttachmentData>[];
  AttachmentStore? _attachmentStore;
  bool _picking = false;

  /// 向导步骤：0=类型选择，1=分类选择，2=填单保存。
  int _step = 0;

  static const _typeMeta = {
    'expense': ('支出', Icons.south_west, '记录花销，计入支出分类'),
    'income': ('收入', Icons.north_east, '记录进账，计入收入分类'),
    'transfer': ('转账', Icons.swap_horiz, '从一个账户转到另一个账户'),
    'adjust': ('调账', Icons.repeat, '余额调整（入口在资产页）'),
  };

  /// 类型选择顺序（与 _typeMeta 一一对应）。
  static const _typeOrder = ['expense', 'income', 'transfer', 'adjust'];

  /// 记账入口展示顺序（调账入口在资产页，此处不展示）
  static const _entryOrder = ['expense', 'income', 'transfer'];

  @override
  void initState() {
    super.initState();
    _type = widget.initialType ?? 'expense';
    if (widget.initialType == 'adjust') {
      _step = 1; // 调账跳过分类直达表单
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<Category> _categoriesOf(String type) {
    final nodes = ref.watch(categoriesControllerProvider);
    return [
      for (final node in nodes) ..._allOf(node).where((c) => c.type == type),
    ];
  }

  List<Category> _allOf(CategoryNode node) => [
    node.category,
    ...node.children.expand((c) => _allOf(c)),
  ];

  String get _typeLabel => _typeMeta[_type]!.$1;

  void _resetForm() {
    _amountCtrl.clear();
    _noteCtrl.clear();
    _accountId = null;
    _fromAccountId = null;
    _toAccountId = null;
    _categoryId = null;
    _selectedTagIds.clear();
    _selectedDate = DateTime.now();
    _pendingAttachments.clear();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final journalId = ref
        .read(journalsControllerProvider.notifier)
        .currentJournalId;
    if (journalId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前没有账本')));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (_type == 'transfer') {
      final fromId = _fromAccountId;
      final toId = _toAccountId;
      if (fromId == null || toId == null) {
        messenger.showSnackBar(const SnackBar(content: Text('请选择转出与转入账户')));
        return;
      }
      if (fromId == toId) {
        messenger.showSnackBar(const SnackBar(content: Text('转出与转入账户不能相同')));
        return;
      }
      setState(() => _submitting = true);
      try {
        await ref
            .read(transactionsControllerProvider.notifier)
            .transfer(
              journalId: journalId,
              fromAccountId: fromId,
              toAccountId: toId,
              amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
              datetime: _selectedDate,
              note: _noteCtrl.text.trim(),
            );
        messenger.showSnackBar(const SnackBar(content: Text('转账成功')));
        setState(() {
          _step = 0;
          _type = 'expense';
          _resetForm();
        });
      } on StateError catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('转账失败：$e')));
      } finally {
        if (mounted) setState(() => _submitting = false);
      }
      return;
    }
    final accountId = _accountId;
    if (accountId == null) return;
    setState(() => _submitting = true);
    try {
      final tx = await ref
          .read(transactionsControllerProvider.notifier)
          .add(
            journalId: journalId,
            accountId: accountId,
            type: _type,
            amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
            categoryId: _type == 'adjust' ? null : _categoryId,
            datetime: _selectedDate,
            note: _noteCtrl.text.trim(),
            tagIds: _selectedTagIds.isEmpty ? null : _selectedTagIds.toList(),
          );
      for (final att in _pendingAttachments) {
        await _attachmentStore!.attachToTx(att.id, tx.id);
      }
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      messenger.showSnackBar(const SnackBar(content: Text('记账成功')));
      setState(() {
        _step = 0;
        _type = 'expense';
        _resetForm();
      });
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('记账失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 分类页内直接新建分类（创建后自动选中并进入表单）。
  Future<void> _createCategory() async {
    final messenger = ScaffoldMessenger.of(context);
    final nameCtrl = TextEditingController();
    String? pickedIcon;
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('新建$_typeLabel分类'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '名称',
                  border: OutlineInputBorder(),
                ),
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
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (created == null || created.isEmpty || !mounted) return;
    try {
      final journalId = ref
          .read(journalsControllerProvider.notifier)
          .currentJournalId;
      if (journalId == null) {
        messenger.showSnackBar(const SnackBar(content: Text('当前没有账本')));
        return;
      }
      final cat = await ref
          .read(categoriesControllerProvider.notifier)
          .create(
            journalId: journalId,
            name: created,
            type: _type,
            icon: pickedIcon ?? 'material:category',
          );
      if (!mounted) return;
      setState(() {
        _categoryId = cat.id;
        _step = 2;
      });
      messenger.showSnackBar(const SnackBar(content: Text('分类已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _pickAttachments() async {
    final picks = await FilePicker.pickFiles(
      type: FileType.image,
      // ignore: deprecated_member_use
      allowMultiple: true,
    );
    if (picks.isEmpty) return;
    setState(() => _picking = true);
    try {
      _attachmentStore ??= AttachmentStore(ref.read(databaseProvider));
      for (final file in picks) {
        final bytes = await file.readAsBytes();
        try {
          final att = await _attachmentStore!.saveBytes(file.name, bytes);
          if (mounted) setState(() => _pendingAttachments.add(att));
        } on StateError catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(e.message)));
          }
        }
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeAttachment(AttachmentData att) {
    setState(() => _pendingAttachments.remove(att));
    _attachmentStore?.delete(att.id);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_step > 0) {
          // 逐级回退属于一次导航：重置退出判定，避免跨页/跨步累积
          ref.read(backExitGuardProvider.notifier).reset();
          setState(() {
            if (_step == 2 && (_type == 'adjust' || _type == 'transfer')) {
              _step = 0; // 转账/调账跳过分类步，返回直达类型选择
            } else {
              _step -= 1;
            }
          });
          return;
        }
        // 第一级（类型选择）：与一级页共用同一退出判定（切页时统一重置，防误判）
        if (ref.read(backExitGuardProvider.notifier).registerPress()) {
          SystemNavigator.pop();
          return;
        }
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('再按一次返回退出应用'),
              duration: Duration(seconds: 2),
            ),
          );
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _step > 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(
                    () => _step = _step == 2 && _type != 'adjust' ? 1 : 0,
                  ),
                )
              : null,
          title: Text(_step == 0 ? '记一笔' : (_step == 1 ? '选择分类' : '记一笔')),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: _buildStepBar(),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: switch (_step) {
                0 => _buildTypeStep(context),
                1 => _buildCategoryStep(context),
                _ => _buildFormStep(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 现代步骤条：三圆点（当前实心 / 已完成描边 / 未到浅灰）+ 当前步骤标题与副说明。
  Widget _buildStepBar() {
    final scheme = Theme.of(context).colorScheme;
    const titles = ['选择类型', '选择分类', '填写信息'];
    final categories = _categoriesOf(_type);
    final subtitles = [
      _typeMeta[_type]!.$3,
      '$_typeLabel · ${categories.length} 个分类',
      '填写金额与账户',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              _stepDot(i, scheme),
              if (i != 2)
                Expanded(
                  child: Container(
                    height: 2,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    color: i < _step ? scheme.primary : AppTokens.hairline,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Text(titles[_step], style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 2),
        Text(
          subtitles[_step],
          style: const TextStyle(fontSize: 12.5, color: AppTokens.textTertiary),
        ),
      ],
    );
  }

  Widget _stepDot(int i, ColorScheme scheme) {
    if (i == _step) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
      );
    }
    if (i < _step) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.primary, width: 2),
        ),
      );
    }
    return Container(
      width: 10,
      height: 10,
      decoration: const BoxDecoration(
        color: AppTokens.surfaceSunk,
        shape: BoxShape.circle,
      ),
    );
  }

  void _onTypeChanged(int index) {
    final key = _typeOrder[index];
    setState(() {
      _type = key;
      _categoryId = null;
      _step = (key == 'transfer' || key == 'adjust') ? 2 : 1;
    });
  }

  Widget _buildTypeStep(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: '记账类型',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _entryOrder.length; i++) ...[
                _TypeEntryTile(
                  label: _typeMeta[_entryOrder[i]]!.$1,
                  hint: _typeMeta[_entryOrder[i]]!.$3,
                  icon: _typeMeta[_entryOrder[i]]!.$2,
                  color: _typeColor(_entryOrder[i]),
                  onTap: () => _onTypeChanged(_typeOrder.indexOf(_entryOrder[i])),
                ),
                if (i != _entryOrder.length - 1) const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Color _typeColor(String type) => switch (type) {
    'expense' => Colors.red,
    'income' => Colors.green,
    'transfer' => Colors.blue,
    _ => Colors.orange,
  };

  Widget _buildCategoryStep(BuildContext context) {
    final categories = _categoriesOf(_type);
    if (categories.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.category_outlined,
          title: '该类型暂无分类',
          action: SoftButton(
            label: '新建分类',
            icon: Icons.add_circle_outline,
            variant: SoftButtonVariant.secondary,
            onPressed: _createCategory,
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const spacing = 8.0;
          final itemWidth = (constraints.maxWidth - spacing * 3) / 4;
          return Align(
            alignment: Alignment.topLeft,
            child: Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final c in categories)
                  _categoryTile(
                    width: itemWidth,
                    label: c.name,
                    storedIcon: c.icon,
                    selected: _categoryId == c.id,
                    onTap: () => setState(() {
                      _categoryId = c.id;
                      _step = 2;
                    }),
                  ),
                _categoryTile(
                  width: itemWidth,
                  label: '新建分类',
                  icon: Icons.add_circle_outline,
                  selected: false,
                  onTap: _createCategory,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 分类网格单元：圆角 12 方块，选中主色淡底 + 主色描边。
  Widget _categoryTile({
    required double width,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    String? storedIcon,
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: 56,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : AppTokens.surfaceSunk,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? scheme.primary : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (storedIcon != null)
                  StoredIcon(storedIcon,
                      size: 22, fallback: AppIcons.fallbackCategory)
                else
                  Icon(icon, size: 20, color: AppTokens.textSecondary),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.primary : AppTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 账户选择：PickerRow + 底部弹层；沿用原下拉的校验文案。
  Widget _buildAccountPicker({
    required String label,
    required String errorText,
    required int? value,
    required List<AccountBrief> accounts,
    required ValueChanged<int> onChanged,
  }) {
    return FormField<int>(
      initialValue: value,
      validator: (v) => v == null ? errorText : null,
      builder: (field) {
        final selectedName = accounts
            .where((a) => a.id == field.value)
            .map((a) => a.name)
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerRow(
              label: label,
              value: selectedName,
              placeholder: '请选择',
              onTap: () async {
                final picked = await showSoftPickerSheet<int>(
                  context: context,
                  title: label,
                  current: field.value,
                  options: [
                    for (final a in accounts)
                      SoftPickerOption(
                        value: a.id,
                        label: a.name,
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                  ],
                );
                if (picked == null) return;
                field.didChange(picked);
                onChanged(picked);
              },
            ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 4),
                child: Text(
                  field.errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 日期与时间合并选择：先选日期，再选时间（沿用原日期/时间选择逻辑）。
  Future<void> _pickDateTime() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _selectedDate.hour,
        _selectedDate.minute,
      );
    });
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _selectedDate.hour,
        minute: _selectedDate.minute,
      ),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// 表单内切换分类（沿用分类步的选中值回写）。
  Future<void> _pickCategory(List<Category> categories) async {
    final picked = await showSoftPickerSheet<int>(
      context: context,
      title: '选择分类',
      current: _categoryId,
      options: [
        for (final c in categories)
          SoftPickerOption(
            value: c.id,
            label: c.name,
            icon: Icons.category_outlined,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _categoryId = picked);
  }

  Widget _buildFormStep(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final activeAccounts = accounts.where((a) => a.active).toList();
    final categories = _categoriesOf(_type);
    final categoryName = categories
        .where((c) => c.id == _categoryId)
        .map((c) => c.name)
        .firstOrNull;
    final isTransfer = _type == 'transfer';

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          SectionCard(
            title: '金额',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _typeColor(_type).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isTransfer
                        ? '转账'
                        : '$_typeLabel · ${categoryName ?? '未选分类'}',
                    style: TextStyle(
                      color: _typeColor(_type),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _amountCtrl,
                  builder: (context, value, child) {
                    final text = value.text.trim();
                    return AmountText(
                      text.isEmpty ? '¥0.00' : '¥$text',
                      size: AmountSize.hero,
                      color: Theme.of(context).colorScheme.primary,
                    );
                  },
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _amountCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '金额（元）'),
                  validator: (value) {
                    final fen = _parseYuanToFen(value ?? '');
                    if (fen == null) return '请输入有效金额';
                    if (fen <= 0) return '金额必须大于0';
                    if (fen > 999999999) return '金额过大';
                    return null;
                  },
                ),
              ],
            ),
          ),
          SectionCard(
            title: '记账信息',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isTransfer) ...[
                  _buildAccountPicker(
                    label: '转出账户',
                    errorText: '请选择转出账户',
                    value: _fromAccountId,
                    accounts: activeAccounts,
                    onChanged: (v) => setState(() => _fromAccountId = v),
                  ),
                  _buildAccountPicker(
                    label: '转入账户',
                    errorText: '请选择转入账户',
                    value: _toAccountId,
                    accounts: activeAccounts,
                    onChanged: (v) => setState(() => _toAccountId = v),
                  ),
                ] else
                  _buildAccountPicker(
                    label: '账户',
                    errorText: '请选择账户',
                    value: _accountId,
                    accounts: activeAccounts,
                    onChanged: (v) => setState(() => _accountId = v),
                  ),
                PickerRow(
                  label: '日期',
                  value: DateFormat('yyyy-MM-dd HH:mm').format(_selectedDate),
                  icon: Icons.event_outlined,
                  onTap: _pickDateTime,
                ),
                if (!isTransfer)
                  PickerRow(
                    label: '分类',
                    value: categoryName,
                    placeholder: '请选择',
                    icon: Icons.category_outlined,
                    onTap: categories.isEmpty
                        ? null
                        : () => _pickCategory(categories),
                  ),
              ],
            ),
          ),
          SectionCard(
            title: '备注',
            child: TextFormField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
          ),
          SectionCard(
            title: '标签',
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in ref.watch(tagsControllerProvider))
                    TagPill(
                      label: tag.name,
                      selected: _selectedTagIds.contains(tag.id),
                      onTap: () => setState(() {
                        if (_selectedTagIds.contains(tag.id)) {
                          _selectedTagIds.remove(tag.id);
                        } else {
                          _selectedTagIds.add(tag.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          SectionCard(
            title: '来源',
            child: SoftListTile(
              title: '来源',
              icon: Icons.autorenew,
              trailingText: '手动',
              dense: true,
              subtitle: '保存后可在流水详情中设置「周期」自动生成',
            ),
          ),
          SectionCard(
            title: '附件',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_pendingAttachments.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final att in _pendingAttachments)
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                att.data ?? Uint8List(0),
                                width: 72,
                                height: 72,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox(width: 72, height: 72),
                              ),
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: InkWell(
                                onTap: () => _removeAttachment(att),
                                child: const CircleAvatar(
                                  radius: 10,
                                  backgroundColor: Colors.black54,
                                  child: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                SoftButton(
                  label: '添加附件',
                  icon: Icons.attach_file,
                  variant: SoftButtonVariant.secondary,
                  expand: true,
                  onPressed: _picking ? null : _pickAttachments,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SoftButton(
                  label: '上一步',
                  variant: SoftButtonVariant.secondary,
                  expand: true,
                  onPressed: _submitting
                      ? null
                      : () => setState(
                            () => _step =
                                _step == 2 && _type != 'adjust' ? 1 : 0,
                          ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SoftButton(
                  label: isTransfer ? '确认转账' : '保存',
                  variant: SoftButtonVariant.primary,
                  expand: true,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 记账类型入口卡片（明确的「进入下一页」观感：图标色块 + 标题 + 说明 + 右箭头）
class _TypeEntryTile extends StatelessWidget {
  const _TypeEntryTile({
    required this.label,
    required this.hint,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String hint;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
          color: AppTokens.surfaceSunk,
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 21, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.textPrimary)),
                  const SizedBox(height: 3),
                  Text(hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, color: AppTokens.textTertiary)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right,
                size: 20, color: AppTokens.textTertiary),
          ],
        ),
      ),
    );
  }
}
