import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';

/// 标签取色板：12 个低饱和、与主题协调的固定色值。
const List<Color> kTagPalette = <Color>[
  Color(0xFFC0654F), // 砖红
  Color(0xFFD98A5B), // 橙
  Color(0xFFC9A227), // 金
  Color(0xFF6BA368), // 绿
  Color(0xFF3E9C6D), // 深绿
  Color(0xFF4A9DB8), // 青蓝
  Color(0xFF5B7FC7), // 蓝
  Color(0xFF7E6BC4), // 紫
  Color(0xFFB5649B), // 品红
  Color(0xFF8D7B6B), // 棕
  Color(0xFF5B6472), // 灰蓝
  Color(0xFF98A0AE), // 浅灰
];

/// 标签管理页：标签列表（名称/颜色），新建/编辑/删除（重名与引用校验由 controller 处理）。
class TagsManagementScreen extends ConsumerWidget {
  const TagsManagementScreen({super.key});

  Widget _buildNewTag(BuildContext context, TagsController controller) {
    return SoftGroupCard(
      // 三十二期 F3（I3）：不再紧贴下方内容卡片——使用 SoftGroupCard 默认
      // 卡片间标准间距（AppTokens.gapSection = 14），与其它页面一致。
      children: [
        SoftListTile(
          icon: Icons.add,
          title: '新建标签',
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => TagEditDialog(controller: controller),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(tagsControllerProvider);
    final controller = ref.read(tagsControllerProvider.notifier);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        12,
        AppTokens.gapPage,
        12,
      ),
      children: [
        _buildNewTag(context, controller),
        if (tags.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: EmptyState(
              icon: Icons.label_outline,
              title: '暂无标签',
            ),
          )
        else
          // 三十一期 F4（D8=A）：标签行收进分组圆角容器（复用 SoftGroupCard）。
          SoftGroupCard(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: tags.length,
              itemBuilder: (context, index) {
                final tag = tags[index];
                return Column(
                  key: ValueKey<int>(tag.id),
                  children: [
                    if (index > 0)
                      const Padding(
                        padding: EdgeInsets.only(left: 16),
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: AppTokens.hairline,
                        ),
                      ),
                    SoftListTile(
                      leading: CircleAvatar(
                        radius: 12,
                        backgroundColor: tag.color == null
                            ? Colors.grey
                            : _parseColor(tag.color!),
                      ),
                      title: tag.name,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '编辑',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => TagEditDialog(
                                  controller: controller, tag: tag),
                            ),
                          ),
                          IconButton(
                            tooltip: '删除',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('删除标签'),
                                  content: Text(
                                      '确定删除标签「${tag.name}」？关联流水中的该标签将一并移除。'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(false),
                                        child: const Text('取消')),
                                    FilledButton(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(true),
                                        child: const Text('删除')),
                                  ],
                                ),
                              );
                              if (ok == true) {
                                try {
                                  await controller.delete(tag.id);
                                  if (context.mounted) {
                                    showAppToast(context, '已删除「${tag.name}」');
                                  }
                                } on StateError catch (e) {
                                  if (context.mounted) {
                                    showAppToast(context, e.message);
                                  }
                                }
                              }
                            },
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
              onReorderItem: (oldIndex, newIndex) {
                final ids = tags.map((t) => t.id).toList();
                final id = ids.removeAt(oldIndex);
                ids.insert(newIndex, id);
                controller.reorder(ids);
              },
            ),
          ),
      ],
    );
  }

  static Color _parseColor(String hex) {
    final cleaned = hex.replaceAll('#', '');
    final value = int.tryParse(cleaned, radix: 16) ?? 0x9E9E9E;
    return Color(0xFF000000 | value);
  }
}

/// 标签编辑/新建对话框。
class TagEditDialog extends ConsumerStatefulWidget {
  const TagEditDialog({super.key, required this.controller, this.tag});

  final TagsController controller;
  final Tag? tag;

  @override
  ConsumerState<TagEditDialog> createState() => _TagEditDialogState();
}

class _TagEditDialogState extends ConsumerState<TagEditDialog> {
  late final bool _isEdit;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _colorCtrl;
  bool _submitting = false;
  bool _customColor = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.tag != null;
    _nameCtrl = TextEditingController(text: widget.tag?.name ?? '');
    _colorCtrl = TextEditingController(text: widget.tag?.color ?? '');
    _customColor = widget.tag?.color != null &&
        widget.tag!.color!.isNotEmpty &&
        _paletteColorFor(_colorCtrl.text) == null;
  }

  /// 解析 hex 文本为 0xRRGGBB 整数；非法或空返回 null。
  static int? _parseHex(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.isEmpty) return null;
    return int.tryParse(cleaned, radix: 16);
  }

  /// 是否为合法的 `#RRGGBB`（`#` 可省略，大小写不限）。
  static final RegExp _hexPattern = RegExp(r'^#?[0-9a-fA-F]{6}$');

  static bool _isValidHex(String text) => _hexPattern.hasMatch(text.trim());

  /// 若当前文本命中调色板则返回对应色值，否则为 null（视为自定义/无颜色）。
  Color? _paletteColorFor(String hex) {
    final value = _parseHex(hex);
    if (value == null) return null;
    final rgb = value & 0xFFFFFF;
    for (final color in kTagPalette) {
      if ((color.toARGB32() & 0xFFFFFF) == rgb) return color;
    }
    return null;
  }

  static String _hexOf(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _colorCtrl.dispose();
    super.dispose();
  }

  Widget _buildSwatch(Color color) {
    final selected =
        _paletteColorFor(_colorCtrl.text)?.toARGB32() == color.toARGB32();
    return _Swatch(
      color: color,
      selected: selected,
      onTap: () => setState(() {
        _colorCtrl.text = _hexOf(color);
        _customColor = false;
      }),
    );
  }

  Widget _buildNoneSwatch() {
    final selected = _colorCtrl.text.trim().isEmpty;
    return _Swatch(
      selected: selected,
      onTap: () => setState(() {
        _colorCtrl.text = '';
        _customColor = false;
      }),
    );
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      showAppToast(context, '请输入标签名称');
      return;
    }
    final rawColor = _colorCtrl.text.trim();
    if (rawColor.isNotEmpty && !_isValidHex(rawColor)) {
      showAppToast(context, '颜色格式不正确，请输入 #RRGGBB');
      return;
    }
    setState(() => _submitting = true);
    try {
      final color = rawColor.isEmpty ? null : rawColor;
      if (_isEdit) {
        await widget.controller
            .update(widget.tag!.id, name: _nameCtrl.text.trim(), color: color);
      } else {
        await widget.controller.create(_nameCtrl.text.trim(), color: color);
      }
      if (mounted) Navigator.of(context).pop();
      if (mounted) { showAppToast(context, _isEdit ? '标签已更新' : '标签已创建'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } catch (e) {
      if (mounted) { showAppToast(context, '保存失败：$e'); }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit ? '编辑标签' : '新建标签'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            const SizedBox(height: 16),
            Text(
              '颜色',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final color in kTagPalette) _buildSwatch(color),
                _buildNoneSwatch(),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () =>
                    setState(() => _customColor = !_customColor),
                child: Text(_customColor ? '收起自定义' : '自定义'),
              ),
            ),
            if (_customColor)
              TextFormField(
                controller: _colorCtrl,
                onChanged: (_) => setState(() {}),
                decoration:
                    const InputDecoration(labelText: '颜色（#RRGGBB，可选）'),
              ),
          ],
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

/// 调色板色块：选中时描边并显示对勾；`color` 为 null 表示「无颜色」。
class _Swatch extends StatelessWidget {
  const _Swatch({this.color, required this.selected, required this.onTap});

  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color ?? scheme.surfaceContainerHighest,
          shape: BoxShape.circle,
          border: selected
              ? Border.all(color: scheme.onSurface, width: 2.5)
              : Border.all(color: scheme.outlineVariant),
        ),
        child: color == null
            ? Icon(
                selected ? Icons.check : Icons.close,
                size: 18,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              )
            : (selected
                ? const Icon(Icons.check, size: 18, color: Colors.white)
                : null),
      ),
    );
  }
}
