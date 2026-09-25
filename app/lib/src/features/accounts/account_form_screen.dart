import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/picker_row.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../journals/journals_providers.dart';
import 'account_balance_card.dart'
    show
        averageImageLuminance,
        cardFaceAspectRatio,
        darkFaceLuminanceThreshold,
        faceMaskGradient,
        suggestedFaceMaskOpacity;
import 'accounts_controller.dart';
import 'accounts_providers.dart';
import 'card_face_crop_screen.dart'
    show
        CardFaceCropScreen,
        cardFaceStripAspectRatio,
        cardFaceStripOutputHeight;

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
  const AccountFormScreen({
    super.key,
    this.accountId,
    @visibleForTesting this.pickCardFaceBytes,
    @visibleForTesting this.cropCardFace,
    @visibleForTesting this.cropCardFaceStrip,
  });

  /// 为空表示新建；非空表示编辑该账户。
  ///
  /// 三十期 F4（I3/D9=B）：编辑时**只收 accountId**，进页后按 id 从
  /// [accountsControllerProvider] 取**全量**账户（含 `cardFace` /
  /// `cardFaceOpacity` / `cardFaceStrip`）。此前各入口手写
  /// `AccountBrief → Account` 映射分别漏字段，导致保存时卡面/横条被清空。
  final int? accountId;

  /// 测试注入：选图（真实实现用 `image_picker`）。
  final Future<Uint8List?> Function()? pickCardFaceBytes;

  /// 测试注入：进入裁剪并返回结果（真实实现推 [CardFaceCropScreen]）。
  final Future<Uint8List?> Function(BuildContext context, Uint8List bytes)?
      cropCardFace;

  /// 测试注入：额外裁剪「列表行背景横条」（4:1，D12）。
  final Future<Uint8List?> Function(BuildContext context, Uint8List bytes)?
      cropCardFaceStrip;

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

  /// 待保存的卡面字节（编辑时初值为原卡面；`null` = 无卡面）。
  Uint8List? _cardFace;

  /// 待保存的「列表行背景横条」字节（F8/D12；`null` = 默认底色）。
  Uint8List? _cardFaceStrip;

  /// 卡面平均亮度（用于遮罩建议与文字颜色）；null = 未计算。
  double? _faceLuminance;

  /// 用户设定的遮罩不透明度（0–100）；null = 未手动设定（显示亮度建议值）。
  int? _maskOpacity;

  /// 用户是否手动选过图标：一旦选过，名称/类型变化不再自动覆盖。
  bool _iconTouched = false;
  bool _submitting = false;

  /// 本次是否改动过卡面/横条（选新图、移除）——未触碰则保存时整组不写。
  bool _faceTouched = false;

  /// 本次是否改动过遮罩不透明度（拖动滑块）——未触碰则保存时不写。
  bool _opacityTouched = false;

  bool get _isEdit => widget.accountId != null;

  /// 按 [AccountFormScreen.accountId] 从账户状态取全量账户（避免手写映射漏字段）。
  AccountBrief? _findAccount() {
    final id = widget.accountId;
    if (id == null) return null;
    for (final a in ref.read(accountsControllerProvider)) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final account = _findAccount();
    _nameCtrl = TextEditingController(text: account?.name ?? '')
      ..addListener(_onNameChanged);
    _balanceCtrl = TextEditingController(
      text: account == null ? '' : _fenToYuanText(account.initialBalance),
    );
    _noteCtrl = TextEditingController(text: account?.note ?? '');
    _type = account?.type ?? 'cash';
    _icon = account?.icon ?? _defaultIconForType(_type);
    _cardFace = account?.cardFace;
    _cardFaceStrip = account?.cardFaceStrip;
    _maskOpacity = account?.cardFaceOpacity;
    if (_cardFace != null) _recomputeLuminance();
    // 编辑已有账户时视为已选定图标，避免名称/类型变化覆盖存量图标。
    _iconTouched = account != null;
  }

  /// 计算当前卡面亮度（用于遮罩建议值/文字颜色）；失败保持原值。
  Future<void> _recomputeLuminance() async {
    final bytes = _cardFace;
    if (bytes == null) {
      if (mounted) setState(() => _faceLuminance = null);
      return;
    }
    try {
      final lum = await averageImageLuminance(bytes);
      if (mounted && identical(_cardFace, bytes)) {
        setState(() => _faceLuminance = lum);
      }
    } catch (_) {
      // 解码失败：保持默认（按深色处理）。
    }
  }

  /// 当前遮罩不透明度：用户设定优先，否则按亮度建议。
  int get _effectiveMaskOpacity =>
      _maskOpacity ?? suggestedFaceMaskOpacity(_faceLuminance);

  bool get _faceIsDark =>
      _faceLuminance == null ||
      _faceLuminance! < darkFaceLuminanceThreshold;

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

  /// 用 `image_picker` 从相册选图（Web 端同样可用）。
  Future<Uint8List?> _pickFromGallery() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 90,
    );
    if (file == null) return null;
    return file.readAsBytes();
  }

  /// 进入裁剪页（确认返回裁剪后的 PNG；取消返回 null = 不改变原卡面）。
  Future<Uint8List?> _pushCropScreen(
    BuildContext context,
    Uint8List bytes,
  ) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => CardFaceCropScreen(sourceBytes: bytes),
      ),
    );
  }

  /// 进入「列表行背景横条」裁剪页（4:1，D12；独立于卡面裁剪）。
  Future<Uint8List?> _pushStripCropScreen(
    BuildContext context,
    Uint8List bytes,
  ) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => CardFaceCropScreen(
          sourceBytes: bytes,
          aspectRatio: cardFaceStripAspectRatio,
          outputHeight: cardFaceStripOutputHeight,
          frameHint: '再裁剪一条 4:1 横条，用作「选择账户」列表行的背景',
        ),
      ),
    );
  }

  /// 选择卡面：选图 → **必须进裁剪页** → 确认才写入待保存状态；取消则不动。
  Future<void> _pickCardFace() async {
    final pick = widget.pickCardFaceBytes ?? _pickFromGallery;
    final bytes = await pick();
    if (bytes == null || !mounted) return;
    final crop = widget.cropCardFace ?? _pushCropScreen;
    final cropped = await crop(context, bytes);
    if (cropped == null || !mounted) return; // 取消：不改动
    // D12：额外裁剪一条 4:1「列表行背景横条」（独立于卡面裁剪，用同一原图）。
    final cropStrip = widget.cropCardFaceStrip ?? _pushStripCropScreen;
    final strip = await cropStrip(context, bytes);
    if (!mounted) return;
    setState(() {
      _cardFace = cropped;
      _cardFaceStrip = strip; // 未裁横条则为 null（保持默认底色）
      _maskOpacity = null; // 新卡面：回到按亮度建议
      _faceLuminance = null;
      _faceTouched = true;
    });
    _recomputeLuminance();
    if (mounted) showAppToast(context, '已选择卡面，保存后生效');
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(accountsControllerProvider.notifier);
    final name = _nameCtrl.text.trim();
    final note = _noteCtrl.text.trim();
    final initialBalance = _parseYuanToFen(_balanceCtrl.text) ?? 0;
    final faceOpacity = _cardFace == null ? null : _effectiveMaskOpacity;
    final faceStrip = _cardFace == null ? null : _cardFaceStrip;
    // 三十期 F4 / D9=B：字段级「未触碰不写」——只把本次确实改过的卡面相关
    // 字段提交给控制器，避免只调遮罩时误清空卡面/横条。
    final faceTouched = _faceTouched;
    final opacityTouched = _faceTouched || _opacityTouched;
    setState(() => _submitting = true);
    try {
      if (_isEdit) {
        await notifier.update(
          widget.accountId!,
          name: name,
          type: _type,
          icon: _icon,
          initialBalance: initialBalance,
          note: note,
          cardFace: faceTouched ? _cardFace : null,
          cardFaceOpacity: opacityTouched ? faceOpacity : null,
          cardFaceStrip: faceStrip,
          writeCardFaceStrip: faceTouched,
          clearCardFace: faceTouched && _cardFace == null,
        );
      } else {
        final journalId =
            ref.read(journalsControllerProvider.notifier).currentJournalId;
        if (journalId == null) {
          showAppToast(context, '当前没有账本');
          return;
        }
        await notifier.create(
          journalId: journalId,
          name: name,
          type: _type,
          icon: _icon,
          initialBalance: initialBalance,
          note: note,
          cardFace: _cardFace,
          cardFaceOpacity: faceOpacity,
          cardFaceStrip: faceStrip,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
      if (mounted) { showAppToast(context, _isEdit ? '账户已更新' : '账户已创建'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } catch (e) {
      if (mounted) { showAppToast(context, '保存失败：$e'); }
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

  /// 「卡面图片」项：选择 / 预览（含遮罩实时预览）/ 不透明度滑块 / 移除。
  ///
  /// 二十八期 F2 选择卡面；二十九期 F6 追加遮罩不透明度无极调节。
  Widget _buildCardFaceField() {
    final hasFace = _cardFace != null;
    final opacity = _effectiveMaskOpacity;
    final suggested = suggestedFaceMaskOpacity(_faceLuminance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PickerRow(
          label: '卡面图片',
          value: hasFace ? '已设置' : '未设置',
          boxed: true,
          onTap: _submitting ? null : _pickCardFace,
        ),
        if (hasFace) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: cardFaceAspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_cardFace!, fit: BoxFit.cover),
                  // 实时预览：与详情页卡面同一遮罩渐变（F6）。
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: faceMaskGradient(
                        isDark: _faceIsDark,
                        opacity: opacity,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(
                Icons.opacity,
                size: 18,
                color: AppTokens.textSecondary,
              ),
              Expanded(
                child: Slider(
                  value: opacity.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() {
                            _maskOpacity = v.round();
                            _opacityTouched = true;
                          }),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '$opacity%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _submitting
                    ? null
                    : () => setState(() {
                          _cardFace = null;
                          _cardFaceStrip = null;
                          _maskOpacity = null;
                          _faceLuminance = null;
                          _faceTouched = true;
                        }),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('移除卡面图片'),
              ),
            ],
          ),
          if (_faceLuminance != null && opacity < suggested)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Text(
                '建议不低于 $suggested%（保证卡面文字可读）',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
        ],
      ],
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
                _buildCardFaceField(),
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
