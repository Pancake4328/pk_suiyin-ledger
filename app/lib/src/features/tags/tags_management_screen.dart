import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';

/// 标签管理页：标签列表（名称/颜色），新建/编辑/删除（重名与引用校验由 controller 处理）。
class TagsManagementScreen extends ConsumerWidget {
  const TagsManagementScreen({super.key});

  Widget _buildNewTag(BuildContext context, TagsController controller) {
    return SoftGroupCard(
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
    if (tags.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          12,
        ),
        children: [
          _buildNewTag(context, controller),
          const SizedBox(height: 24),
          const EmptyState(
            icon: Icons.label_outline,
            title: '暂无标签',
          ),
        ],
      );
    }
    final groups = <String, List<Tag>>{};
    for (final tag in tags) {
      final key = tag.name.substring(0, 1).toUpperCase();
      groups.putIfAbsent(key, () => []).add(tag);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        12,
        AppTokens.gapPage,
        12,
      ),
      children: [
        _buildNewTag(context, controller),
        for (final entry in groups.entries)
          SoftGroupCard(
            title: entry.key,
            children: [
              for (final tag in entry.value)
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
                          builder: (_) =>
                              TagEditDialog(controller: controller, tag: tag),
                        ),
                      ),
                      IconButton(
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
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
                              messenger.showSnackBar(SnackBar(
                                  content: Text('已删除「${tag.name}」')));
                            } on StateError catch (e) {
                              messenger.showSnackBar(
                                  SnackBar(content: Text(e.message)));
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
            ],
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

  @override
  void initState() {
    super.initState();
    _isEdit = widget.tag != null;
    _nameCtrl = TextEditingController(text: widget.tag?.name ?? '');
    _colorCtrl = TextEditingController(text: widget.tag?.color ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _colorCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_nameCtrl.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('请输入标签名称')));
      return;
    }
    setState(() => _submitting = true);
    try {
      final color =
          _colorCtrl.text.trim().isEmpty ? null : _colorCtrl.text.trim();
      if (_isEdit) {
        await widget.controller
            .update(widget.tag!.id, name: _nameCtrl.text.trim(), color: color);
      } else {
        await widget.controller.create(_nameCtrl.text.trim(), color: color);
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(
          SnackBar(content: Text(_isEdit ? '标签已更新' : '标签已创建')));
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
            TextFormField(
              controller: _colorCtrl,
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
