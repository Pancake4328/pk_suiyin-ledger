import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/tag_pill.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_providers.dart';
import '../tags/tags_management_screen.dart';
import 'transactions_providers.dart';
import 'tx_category_picker_screen.dart';

const _boxedOutlineBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppTokens.radiusControl)),
  borderSide: BorderSide(color: AppTokens.hairline),
);

int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 编辑流水二级页（二十五期 F5）。
///
/// 观感「表示」类似记一笔（金额 hero、日期/时间、账户、分类、标签、备注），
/// 但**类型固定**：不存在收支切换入口，是支出就只显示支出分类、是收入就只显示
/// 收入分类；分类通过次页 [TxCategoryPickerScreen] 选择。
/// 转账/调账无分类，不显示分类项（保持既有处理）。
class TxEditScreen extends ConsumerStatefulWidget {
  const TxEditScreen({super.key, required this.tx});

  final Transaction tx;

  @override
  ConsumerState<TxEditScreen> createState() => _TxEditScreenState();
}

class _TxEditScreenState extends ConsumerState<TxEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;

  /// 固定为原流水类型，编辑过程中不可更改。
  late final String _type;
  late int? _accountId;
  late int? _categoryId;
  late DateTime _datetime;
  final _selectedTagIds = <int>{};
  bool _submitting = false;

  bool get _isCategoryType => _type == 'expense' || _type == 'income';

  bool get _isTransfer => _type == 'transfer_out' || _type == 'transfer_in';

  String get _typeLabel => switch (_type) {
        'income' => '收入',
        'transfer_out' || 'transfer_in' => '转账',
        'adjust' => '调账',
        _ => '支出',
      };

  @override
  void initState() {
    super.initState();
    final tx = widget.tx;
    _amountCtrl = TextEditingController(text: (tx.amount / 100).toStringAsFixed(2));
    _noteCtrl = TextEditingController(text: tx.note);
    _type = tx.type;
    _accountId = tx.accountId;
    _categoryId = tx.categoryId;
    _datetime = tx.datetime;

    // 预载标签并回填该笔已有标签（写库口径与记一笔一致）。
    final db = ref.read(databaseProvider);
    final tagsNotifier = ref.read(tagsControllerProvider.notifier);
    Future(() async {
      await tagsNotifier.load();
      final refs =
          await (db.select(db.txTags)..where((t) => t.txId.equals(tx.id))).get();
      if (!mounted) return;
      setState(() {
        _selectedTagIds
          ..clear()
          ..addAll(refs.map((r) => r.tagId));
      });
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _createTag() async {
    final controller = ref.read(tagsControllerProvider.notifier);
    final before = ref.read(tagsControllerProvider).map((t) => t.id).toSet();
    await showDialog<void>(
      context: context,
      builder: (_) => TagEditDialog(controller: controller),
    );
    final created =
        ref.read(tagsControllerProvider).where((t) => !before.contains(t.id));
    if (created.isNotEmpty && mounted) {
      setState(() => _selectedTagIds.add(created.first.id));
    }
  }

  Widget _accountPicker(List<AccountBrief> accounts) {
    return FormField<int>(
      initialValue: _accountId,
      validator: (v) => v == null ? '请选择账户' : null,
      builder: (field) {
        final selectedName = accounts
            .where((a) => a.id == field.value)
            .map((a) => a.name)
            .firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerRow(
              label: _isTransfer ? '转出账户' : '账户',
              value: selectedName,
              placeholder: '请选择',
              boxed: true,
              onTap: () async {
                final picked = await showSoftPickerSheet<int>(
                  context: context,
                  title: _isTransfer ? '转出账户' : '账户',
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
                FocusManager.instance.primaryFocus?.unfocus();
                if (picked == null || !mounted) return;
                field.didChange(picked);
                setState(() => _accountId = picked);
              },
            ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 4),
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

  Widget _categoryPicker(Map<int, String> pathNames) {
    return FormField<int>(
      initialValue: _categoryId,
      validator: (v) => v == null ? '请选择分类' : null,
      builder: (field) {
        final name = field.value == null ? null : pathNames[field.value];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerRow(
              label: '分类',
              value: name,
              placeholder: '请选择',
              boxed: true,
              onTap: () async {
                final picked = await Navigator.of(context).push<int>(
                  MaterialPageRoute(
                    builder: (_) => TxCategoryPickerScreen(
                      type: _type,
                      selectedId: field.value,
                    ),
                  ),
                );
                if (picked == null || !mounted) return;
                field.didChange(picked);
                setState(() => _categoryId = picked);
              },
            ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 4),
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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _submitting = true);
    try {
      await ref.read(transactionsControllerProvider.notifier).update(
            widget.tx.id,
            accountId: _accountId,
            amount: _parseYuanToFen(_amountCtrl.text) ?? widget.tx.amount,
            // 类型固定不可切换；非收支类型沿用原分类（转账/调账无分类）。
            categoryId: _isCategoryType ? _categoryId : widget.tx.categoryId,
            datetime: _datetime,
            note: _noteCtrl.text.trim(),
            tagIds: _selectedTagIds.toList(),
          );
      await ref.read(accountsControllerProvider.notifier).load();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      messenger.showSnackBar(const SnackBar(content: Text('流水已更新')));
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
    final accounts = ref
        .watch(accountsControllerProvider)
        .where((a) => a.active)
        .toList();
    final pathNames = buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final categoryName = _categoryId == null ? null : pathNames[_categoryId];
    final typeColor = AppTokens.colorForTxType(_type);

    return Scaffold(
      appBar: AppBar(title: const Text('编辑流水')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.gapPage,
            16,
            AppTokens.gapPage,
            16 + AppTokens.navFloatingInset,
          ),
          children: [
            // 只读类型标识：编辑页不提供收支切换。
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _isCategoryType
                    ? '$_typeLabel · ${categoryName ?? '未选分类'}'
                    : _typeLabel,
                style: TextStyle(color: typeColor, fontWeight: FontWeight.w600),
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
                        initialDate: _datetime,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      FocusManager.instance.primaryFocus?.unfocus();
                      if (picked != null && mounted) {
                        setState(() {
                          _datetime = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            _datetime.hour,
                            _datetime.minute,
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
                        DateFormat('yyyy-MM-dd').format(_datetime),
                        style: const TextStyle(fontSize: 14),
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
                          hour: _datetime.hour,
                          minute: _datetime.minute,
                        ),
                        builder: (ctx, child) => MediaQuery(
                          data: MediaQuery.of(ctx)
                              .copyWith(alwaysUse24HourFormat: true),
                          child: child!,
                        ),
                      );
                      FocusManager.instance.primaryFocus?.unfocus();
                      if (picked != null && mounted) {
                        setState(() {
                          _datetime = DateTime(
                            _datetime.year,
                            _datetime.month,
                            _datetime.day,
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
                        DateFormat('HH:mm').format(_datetime),
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _accountPicker(accounts),
            if (_isCategoryType) ...[
              const SizedBox(height: 16),
              _categoryPicker(pathNames),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '标签（可多选）',
                style: Theme.of(context).textTheme.bodySmall,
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
                      if (!_selectedTagIds.remove(tag.id)) {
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
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            const SizedBox(height: 24),
            SoftButton(
              label: '保存',
              variant: SoftButtonVariant.primary,
              expand: true,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
