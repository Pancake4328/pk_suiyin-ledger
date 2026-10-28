import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../accounts/account_picker_sheet.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../tags/tags_management_screen.dart';
import '../accounts/accounts_controller.dart';
import '../../shared/app_theme.dart';
import '../../shared/back_exit_guard.dart';
import '../../shared/category_depth.dart';
import '../../shared/category_display.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/account_balance_text.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/category_picker_grid.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/tag_pill.dart';
import 'attachment_store.dart';
import 'recurrence.dart';
import 'recurrence_editor.dart';
import 'recurrence_service.dart';
import 'transactions_providers.dart';

const _boxedOutlineBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppTokens.radiusControl)),
  borderSide: BorderSide(color: AppTokens.hairline),
);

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
  final _amountFocus = FocusNode();

  /// 关闭当前键盘焦点：既清掉记账页自身的金额框焦点，也清掉备注等
  /// 其它输入框的残留焦点（选择器/弹层返回后统一调用）。
  void _dismissKeyboard() {
    _amountFocus.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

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

  /// 「设为周期记账」开关与已选周期（关闭/未选时为 null → 零影响）。
  bool _recurEnabled = false;
  RecurrenceDraft? _recurrence;

  /// 内嵌周期编辑器状态（保存时读取其 `draft`/`isValid`）。
  final _recurrenceFormKey = GlobalKey<RecurrenceEditorFormState>();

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
    // 仅进入页面时聚焦一次；选择器返回后不再自动聚焦（见 F2-2）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _amountFocus.requestFocus();
    });
    _type = widget.initialType ?? 'expense';
    if (widget.initialType == 'adjust') {
      _step = 2; // 调账跳过分类直达表单
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _amountFocus.dispose();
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
    _recurEnabled = false;
    _recurrence = null;
  }

  /// 当前周期的「下一期」日期：由所选日期按规则推算（本笔不算已生成）。
  ///
  /// 仅当规则字段合法时展示，避免编辑过程中的中间态报错。
  DateTime? get _recurrenceNextDate {
    final r = _recurrence;
    if (r == null || !RecurrenceFreq.dayValid(r.freq, r.day)) return null;
    return RecurrenceService.nextDate(
      Recurrence(freq: r.freq, day: r.day, auto: r.auto),
      _selectedDate,
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final journalId = ref
        .read(journalsControllerProvider.notifier)
        .currentJournalId;
    if (journalId == null) {
      showAppToast(context, '当前没有账本');
      return;
    }
    if (_type == 'transfer') {
      final fromId = _fromAccountId;
      final toId = _toAccountId;
      if (fromId == null || toId == null) {
        showAppToast(context, '请选择转出与转入账户');
        return;
      }
      if (fromId == toId) {
        showAppToast(context, '转出与转入账户不能相同');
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
        if (mounted) { showAppToast(context, '转账成功'); }
        setState(() {
          _step = 0;
          _type = 'expense';
          _resetForm();
        });
      } on StateError catch (e) {
        if (mounted) { showAppToast(context, e.message); }
      } catch (e) {
        if (mounted) { showAppToast(context, '转账失败：$e'); }
      } finally {
        if (mounted) setState(() => _submitting = false);
      }
      return;
    }
    final accountId = _accountId;
    if (accountId == null) return;
    RecurrenceDraft? recurrence;
    if (_recurEnabled) {
      // 以共享周期编辑器的字段与校验为准（与设置页同一实现）。
      final editorState = _recurrenceFormKey.currentState;
      if (editorState == null || !editorState.isValid) {
        showAppToast(context, '请输入有效的日期');
        return;
      }
      recurrence = editorState.draft;
    }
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
      // 该笔本身成为「源规则」：从下一期开始生成（不会把本笔当作已生成的第一期）。
      // 复用设置页同一创建路径 RecurrenceService.setRecurrence。
      if (_recurEnabled && recurrence != null) {
        await RecurrenceService(ref.read(databaseProvider)).setRecurrence(
          tx.id,
          Recurrence(
            freq: recurrence.freq,
            day: recurrence.day,
            auto: recurrence.auto,
          ),
        );
      }
      for (final att in _pendingAttachments) {
        await _attachmentStore!.attachToTx(att.id, tx.id);
      }
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).loadInitial();
      await ref.read(budgetsControllerProvider.notifier).load();
      if (mounted) { showAppToast(context, '记账成功'); }
      setState(() {
        _step = 0;
        _type = 'expense';
        _resetForm();
      });
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } catch (e) {
      if (mounted) { showAppToast(context, '记账失败：$e'); }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 分类页内新建分类（创建后自动选中并进入表单）。
  ///
  /// 传 [parent] 时在其下新建子分类（长按触发），受三级上限约束
  /// （[parentDepth] 为父分类层级，一级 = 1）；不传则新建一级分类。
  Future<void> _createCategory({CategoryNode? parent, int parentDepth = 1}) async {
    if (parent != null && !canCreateChildAtDepth(parentDepth)) {
      showAppToast(context, maxCategoryDepthMessage);
      return;
    }
    var typedName = '';
    String? pickedIcon;
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(parent == null ? '新建$_typeLabel分类' : '新建子分类'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                autofocus: true,
                onChanged: (v) => typedName = v,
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
              if (parent != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  // 三十二期 F6：与页面其它「次要说明」同字号同色（不再用裸灰色字面量）。
                  child: Text('父分类：${parent.category.name}',
                      style: const TextStyle(
                          fontSize: AppTokens.fontTileSubtitle,
                          color: AppTokens.textTertiary)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(typedName.trim()),
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    _dismissKeyboard();
    if (created == null || created.isEmpty || !mounted) return;
    try {
      final journalId = ref
          .read(journalsControllerProvider.notifier)
          .currentJournalId;
      if (journalId == null) {
        showAppToast(context, '当前没有账本');
        return;
      }
      final cat = await ref
          .read(categoriesControllerProvider.notifier)
          .create(
            journalId: journalId,
            parentId: parent?.category.id,
            name: created,
            type: _type,
            icon: pickedIcon ?? 'material:category',
          );
      if (!mounted) return;
      setState(() {
        _categoryId = cat.id;
        _step = 2;
      });
      showAppToast(context, '分类已创建');
    } on StateError catch (e) {
      showAppToast(context, e.message);
    }
  }

  /// 该类型的顶级分类节点（已按 sort 排序，供 DFS 平铺使用）。
  ///
  /// 必须用 `ref.watch`：分类步在 build 中消费它，别处（如设置页）新增分类后
  /// 需要本页自动重建，否则会一直停留在旧分类列表（需重进才可见）。
  List<CategoryNode> _treeOf(String type) {
    final nodes = ref.watch(categoriesControllerProvider);
    return [
      for (final node in nodes)
        if (node.category.type == type) node,
    ];
  }

  /// 点击分类格子：直接选中并进入表单（不再下钻次级页）。
  void _onPickCategory(int categoryId) {
    _dismissKeyboard();
    setState(() {
      _categoryId = categoryId;
      _step = 2;
    });
  }

  /// 表单内直接新建标签（复用标签管理对话框，创建后自动选中）。
  Future<void> _createTag() async {
    final controller = ref.read(tagsControllerProvider.notifier);
    final before = ref.read(tagsControllerProvider).map((t) => t.id).toSet();
    await showDialog<void>(
      context: context,
      builder: (_) => TagEditDialog(controller: controller),
    );
    _dismissKeyboard();
    if (!mounted) return;
    final created = ref
        .read(tagsControllerProvider)
        .where((t) => !before.contains(t.id))
        .firstOrNull;
    if (created != null) {
      setState(() => _selectedTagIds.add(created.id));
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
            showAppToast(context, e.message);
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
        showAppToast(context, '再按一次返回退出应用', duration: Duration(seconds: 2));
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _step > 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(
                    () => _step =
                        (_step == 2 && (_type == 'expense' || _type == 'income'))
                            ? 1
                            : 0,
                  ),
                )
              : null,
          title: Text(_step == 0 ? '记一笔' : (_step == 1 ? '选择分类' : '记一笔')),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gapPage,
                4,
                AppTokens.gapPage,
                0,
              ),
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

  /// 现代步骤条：圆点（当前实心 / 已完成描边 / 未到浅灰）+ 当前步骤标题与副说明。
  /// 转账/调账跳过分类步，只显示 2 步；支出/收入保持 3 步。
  Widget _buildStepBar() {
    final scheme = Theme.of(context).colorScheme;
    final isTwoStep = _type == 'transfer' || _type == 'adjust';
    final titles = isTwoStep
        ? const ['选择类型', '填写信息']
        : const ['选择类型', '选择分类', '填写信息'];
    // 表单步在两步流程中是第 2 个圆点（索引 1）
    final visualStep = isTwoStep ? (_step == 2 ? 1 : 0) : _step;
    // 类型步骤（visualStep 0）不显示说明行，其余步骤按流程给出文案。
    final subtitle = switch (visualStep) {
      0 => null,
      1 when isTwoStep => '填写金额与账户',
      1 => '$_typeLabel · 选择分类',
      _ => '填写金额与账户',
    };
    final count = titles.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              _stepDot(i, visualStep, scheme),
              if (i != count - 1)
                Expanded(
                  child: Container(
                    height: 2,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    color:
                        i < visualStep ? scheme.primary : AppTokens.hairline,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Text(titles[visualStep], style: Theme.of(context).textTheme.titleMedium),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              // 三十二期 F6：副说明归「次要说明」层（fontTileSubtitle 12）。
              fontSize: AppTokens.fontTileSubtitle,
              color: AppTokens.textTertiary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _stepDot(int i, int current, ColorScheme scheme) {
    if (i == current) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
      );
    }
    if (i < current) {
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
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        16,
        AppTokens.gapPage,
        16 + AppTokens.navFloatingInset,
      ),
      children: [
        for (var i = 0; i < _entryOrder.length; i++) ...[
          _TypeEntryTile(
            label: _typeMeta[_entryOrder[i]]!.$1,
            icon: _typeMeta[_entryOrder[i]]!.$2,
            color: AppTokens.colorForTxType(_entryOrder[i]),
            onTap: () => _onTypeChanged(_typeOrder.indexOf(_entryOrder[i])),
          ),
          if (i != _entryOrder.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildCategoryStep(BuildContext context) {
    // 二十四期 I3：一次性平铺全部层级（DFS：父紧跟其后，同级保序），
    // 格子文字用完整路径名（复用 buildCategoryPathNames）。
    final flat = flattenCategoryTree(_treeOf(_type));
    if (flat.isEmpty) {
      return EmptyState(
        icon: Icons.category_outlined,
        title: '该类型暂无分类',
        action: SoftButton(
          label: '新建分类',
          icon: Icons.add_circle_outline,
          variant: SoftButtonVariant.secondary,
          onPressed: () => _createCategory(),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        16,
        AppTokens.gapPage,
        16 + AppTokens.navFloatingInset,
      ),
      // 平铺网格抽到 CategoryPickerGrid（二十五期 F5，编辑页分类次页共用）。
      child: CategoryPickerGrid(
        items: flat,
        selectedId: _categoryId,
        onPick: (item) => _onPickCategory(item.node.category.id),
        // 长按建子分类（第 3 级会被 _createCategory 拦截提示）。
        onLongPress: (item) =>
            _createCategory(parent: item.node, parentDepth: item.depth),
        // 新建一级分类入口（既有形态，与分类同级）。
        newTileBuilder: (tileWidth) => SizedBox(
          width: tileWidth,
          child: CategoryGridTile(
            label: '新建分类',
            icon: Icons.add_circle_outline,
            selected: false,
            onTap: () => _createCategory(),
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
        final selectedAccount =
            accounts.where((a) => a.id == field.value).firstOrNull;
        final selectedName = selectedAccount?.name;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerRow(
              label: label,
              value: selectedName,
              placeholder: '请选择',
              boxed: true,
              // 未选账户不显示余额（D6=A）；切换账户后随 field.value 同步更新。
              trailing: selectedAccount == null
                  ? null
                  : AccountBalanceText(selectedAccount.balance),
              onTap: () async {
                final picked = await showAccountPickerSheet(
                  context,
                  title: label,
                  accounts: accounts,
                  current: field.value,
                );
                _dismissKeyboard();
                if (picked == null) return;
                field.didChange(picked);
                onChanged(picked);
              },
            ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 4),
                child: Text(
                  field.errorText!,
                  style: TextStyle(
                    fontSize: AppTokens.fontTileSubtitle,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 「设为周期记账」区块（三十期 F7 / I6）：与账户行等**同款 boxed 容器**
  /// （`surfaceSunk` 底 + 细描边 + `radiusControl` 圆角），不再用突兀的白卡
  /// 再套一层下沉子卡；内嵌共享 [RecurrenceEditorForm]，字段与校验不另起一套。
  Widget _buildRecurrenceCard() {
    return Material(
      color: AppTokens.surfaceSunk,
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          border: Border.all(color: AppTokens.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('设为周期记账'),
              subtitle: const Text('保存后按周期自动生成下一期，本笔不计入已生成'),
              value: _recurEnabled,
              onChanged: (v) => setState(() {
                _recurEnabled = v;
                if (v) {
                  _recurrence ??= RecurrenceDraft(
                    freq: 'monthly',
                    day: _selectedDate.day,
                    auto: true,
                  );
                } else {
                  _recurrence = null;
                }
              }),
            ),
            // 打开开关后：共享周期编辑器**直接内嵌**（不再另起下沉子卡）。
            if (_recurEnabled) ...[
              const SizedBox(height: 4),
              RecurrenceEditorForm(
                key: _recurrenceFormKey,
                freq: _recurrence?.freq ?? 'monthly',
                day: _recurrence?.day ?? _selectedDate.day,
                auto: _recurrence?.auto ?? true,
                onChanged: (d) => setState(() => _recurrence = d),
              ),
              if (_recurrenceNextDate != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 2),
                  child: Text(
                    '下次生成：'
                    '${DateFormat('yyyy-MM-dd').format(_recurrenceNextDate!)}',
                    style: const TextStyle(
                      fontSize: AppTokens.fontTileSubtitle,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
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
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          16,
          AppTokens.gapPage,
          16 + AppTokens.navFloatingInset,
        ),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTokens.colorForTxType(_type).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isTransfer ? '转账' : '$_typeLabel · ${categoryName ?? '未选分类'}',
              style: TextStyle(
                // 三十二期 F6：类型横幅属「内容值」层（fontTileTitle 14.5）。
                fontSize: AppTokens.fontTileTitle,
                color: AppTokens.colorForTxType(_type),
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
            focusNode: _amountFocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '金额（元）'),
            validator: (value) {
              final fen = _parseYuanToFen(value ?? '');
              if (fen == null) return '请输入有效金额';
              if (fen <= 0) return '金额必须大于0';
              if (fen > 999999999) return '金额过大';
              return null;
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _selectedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    _dismissKeyboard();
                    if (picked != null && mounted) {
                      setState(() {
                        _selectedDate = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          _selectedDate.hour,
                          _selectedDate.minute,
                        );
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '日期',
                      border: _boxedOutlineBorder,
                      enabledBorder: _boxedOutlineBorder,
                    ),
                    child: Text(
                      DateFormat('yyyy-MM-dd').format(_selectedDate),
                      style: const TextStyle(
                          fontSize: AppTokens.fontTileTitle,
                          color: AppTokens.textPrimary),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: _selectedDate.hour,
                        minute: _selectedDate.minute,
                      ),
                      builder: (ctx, child) => MediaQuery(
                        data: MediaQuery.of(ctx)
                            .copyWith(alwaysUse24HourFormat: true),
                        child: child!,
                      ),
                    );
                    _dismissKeyboard();
                    if (picked != null && mounted) {
                      setState(() {
                        _selectedDate = DateTime(
                          _selectedDate.year,
                          _selectedDate.month,
                          _selectedDate.day,
                          picked.hour,
                          picked.minute,
                        );
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '时间',
                      border: _boxedOutlineBorder,
                      enabledBorder: _boxedOutlineBorder,
                    ),
                    child: Text(
                      DateFormat('HH:mm').format(_selectedDate),
                      style: const TextStyle(
                          fontSize: AppTokens.fontTileTitle,
                          color: AppTokens.textPrimary),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isTransfer) ...[
            _buildAccountPicker(
              label: '转出账户',
              errorText: '请选择转出账户',
              value: _fromAccountId,
              accounts: activeAccounts,
              onChanged: (v) => setState(() => _fromAccountId = v),
            ),
            const SizedBox(height: 12),
            _buildAccountPicker(
              label: '转入账户',
              errorText: '请选择转入账户',
              value: _toAccountId,
              accounts: activeAccounts,
              onChanged: (v) => setState(() => _toAccountId = v),
            ),
          ] else ...[
            // 三十期 F7 / I6：账户行在前，「设为周期记账」紧随其后。
            // （转账为双行流水，规则表既有约束不支持，故仅在非转账分支提供。）
            _buildAccountPicker(
              label: '账户',
              errorText: '请选择账户',
              value: _accountId,
              accounts: activeAccounts,
              onChanged: (v) => setState(() => _accountId = v),
            ),
            const SizedBox(height: 16),
            _buildRecurrenceCard(),
          ],
          if (!isTransfer) ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '标签（可多选）',
                // 三十二期 F6：与页面其它「次要说明」同字号同色（显式令牌）。
                style: const TextStyle(
                  fontSize: AppTokens.fontTileSubtitle,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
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
                TagPill(
                  label: '新建标签',
                  icon: Icons.add,
                  onTap: _createTag,
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          SoftButton(
            label: '添加附件',
            icon: Icons.attach_file,
            variant: SoftButtonVariant.secondary,
            expand: true,
            onPressed: _picking ? null : _pickAttachments,
          ),
          if (_pendingAttachments.isNotEmpty) ...[
            const SizedBox(height: 8),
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
          ],
          const SizedBox(height: 24),
          SoftButton(
            label: isTransfer ? '确认转账' : '保存',
            variant: SoftButtonVariant.primary,
            expand: true,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// 记账类型入口卡片（明确的「进入下一页」观感：图标色块 + 标题 + 右箭头）
class _TypeEntryTile extends StatelessWidget {
  const _TypeEntryTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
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
              child: Text(
                label,
                style: const TextStyle(
                    // 三十二期 F6：入口标题归「条目标题」层（fontTileTitle 14.5）。
                    fontSize: AppTokens.fontTileTitle,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary),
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
