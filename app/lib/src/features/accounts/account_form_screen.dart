import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../journals/journals_providers.dart';
import 'accounts_providers.dart';

const _accountTypes = {
  '现金': 'cash',
  '银行卡': 'savings',
  '信用卡': 'credit',
  '微信': 'wechat',
  '支付宝': 'alipay',
  '其他': 'other',
};

/// 账户类型 → 默认图标 key（均取自 AppIcons 已注册的 key）。
const _defaultIconByType = <String, String>{
  'cash': 'custom:cash',
  'savings': 'custom:card_savings',
  'credit': 'custom:card_credit',
  'wechat': 'brand:wechat',
  'alipay': 'brand:alipay',
  'other': 'custom:card_bank',
};

String _defaultIconForType(String type) =>
    _defaultIconByType[type] ?? 'custom:card_bank';

/// 账户表单（新建 / 编辑共用，全屏页）。
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.account});

  /// 为空表示新建；非空表示编辑该账户。
  final Account? account;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _noteCtrl;

  late String _type;
  late String _icon;

  /// 用户是否手动选过图标：一旦选过，名称/类型变化不再自动覆盖。
  bool _iconTouched = false;
  bool _submitting = false;

  bool get _isEdit => widget.account != null;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _nameCtrl = TextEditingController(text: account?.name ?? '')
      ..addListener(_onNameChanged);
    _balanceCtrl = TextEditingController(
      text: account == null ? '' : _fenToYuanText(account.initialBalance),
    );
    _noteCtrl = TextEditingController(text: account?.note ?? '');
    _type = account?.type ?? 'cash';
    _icon = account?.icon ?? _defaultIconForType(_type);
    // 编辑已有账户时视为已选定图标，避免名称/类型变化覆盖存量图标。
    _iconTouched = account != null;
  }

  @override
  void dispose() {
    _nameCtrl
      ..removeListener(_onNameChanged)
      ..dispose();
    _balanceCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _onNameChanged() {
    setState(() {
      if (!_iconTouched) {
        _icon = defaultIconForName(_nameCtrl.text);
      }
    });
  }

  int? _parseYuanToFen(String text) {
    final value = double.tryParse(text.trim());
    if (value == null) return null;
    return (value * 100).round();
  }

  /// 分 → 元文本（整数省略小数，否则保留两位）。
  static String _fenToYuanText(int fen) {
    if (fen % 100 == 0) return '${fen ~/ 100}';
    return (fen / 100).toStringAsFixed(2);
  }

  String get _typeLabel =>
      _accountTypes.entries
          .firstWhere(
            (e) => e.value == _type,
            orElse: () => _accountTypes.entries.first,
          )
          .key;

  void _onIconChanged(String? value) {
    setState(() {
      _icon = value ?? defaultIconForName(_nameCtrl.text);
      _iconTouched = true;
    });
  }

  Future<void> _pickType() async {
    final picked = await showSoftPickerSheet<String>(
      context: context,
      title: '账户类型',
      current: _type,
      options: [
        for (final entry in _accountTypes.entries)
          SoftPickerOption(value: entry.value, label: entry.key),
      ],
    );
    if (picked != null) {
      setState(() {
        _type = picked;
        // 用户未手动选过图标时，跟随类型切换为该类型的默认图标。
        if (!_iconTouched) _icon = _defaultIconForType(picked);
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(accountsControllerProvider.notifier);
    final name = _nameCtrl.text.trim();
    final note = _noteCtrl.text.trim();
    final initialBalance = _parseYuanToFen(_balanceCtrl.text) ?? 0;
    setState(() => _submitting = true);
    try {
      if (_isEdit) {
        await notifier.update(
          widget.account!.id,
          name: name,
          type: _type,
          icon: _icon,
          initialBalance: initialBalance,
          note: note,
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
          name: name,
          type: _type,
          icon: _icon,
          initialBalance: initialBalance,
          note: note,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
      messenger.showSnackBar(
          SnackBar(content: Text(_isEdit ? '账户已更新' : '账户已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 与「类型」行 `PickerRow(boxed)` 一致的框样式：圆角 + 细描边 + 同款内边距。
  InputDecoration _fieldDecoration(String label) {
    final primary = Theme.of(context).colorScheme.primary;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          borderSide: BorderSide(color: color),
        );
    return InputDecoration(
      labelText: label,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: border(AppTokens.hairline),
      enabledBorder: border(AppTokens.hairline),
      focusedBorder: border(primary.withValues(alpha: 0.5)),
    );
  }

  /// 给外部无描边的控件补上与输入框一致的外框（圆角 + 细描边）。
  ///
  /// 用 [Container.foregroundDecoration] 让描边覆盖在子控件背景之上，
  /// 避免被子控件自身的圆角底色盖住。
  Widget _boxed(Widget child) {
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        border: Border.all(color: AppTokens.hairline),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: _isEdit ? '编辑账户' : '新建账户',
      bottom: _buildBottom(context),
      children: [
        _buildPreview(context),
        SectionCard(
          title: '基本信息',
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: _fieldDecoration('名称'),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? '请输入账户名称'
                      : null,
                ),
                const SizedBox(height: 18),
                PickerRow(
                  label: '类型',
                  value: _typeLabel,
                  boxed: true,
                  onTap: _pickType,
                ),
                const SizedBox(height: 18),
                _boxed(
                  IconPickerField(
                    value: _icon,
                    fallback: AppIcons.fallbackAccount,
                    onChanged: _onIconChanged,
                  ),
                ),
                const SizedBox(height: 18),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _balanceCtrl,
                  builder: (context, value, child) {
                    final text = value.text.trim();
                    return AmountText(
                      '¥${text.isEmpty ? '0.00' : text}',
                      size: AmountSize.title,
                      color: AppTokens.textPrimary,
                    );
                  },
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _balanceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: _fieldDecoration('初始余额（元，可为空）'),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _noteCtrl,
                  decoration: _fieldDecoration('备注（可选）'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottom(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SoftButton(
            label: '取消',
            variant: SoftButtonVariant.secondary,
            expand: true,
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: SoftButton(
            label: '保存',
            variant: SoftButtonVariant.primary,
            expand: true,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ),
      ],
    );
  }

  /// 顶部预览：大图标 + 账户名（占位「新账户」），随输入实时更新。
  Widget _buildPreview(BuildContext context) {
    final name = _nameCtrl.text.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: AppTokens.gapSection + 8),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.circular(26),
              boxShadow: AppTokens.cardShadow,
            ),
            child: StoredIcon(
              _icon,
              size: 46,
              fallback: AppIcons.fallbackAccount,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            name.isEmpty ? '新账户' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: name.isEmpty
                  ? AppTokens.textTertiary
                  : AppTokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
