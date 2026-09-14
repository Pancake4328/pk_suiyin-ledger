import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../journals/journals_providers.dart';
import 'categories_controller.dart';
import 'categories_providers.dart';

/// 分类管理页：两级分类树（顶级/子级），新建（顶级/子级）、编辑（名称/图标）、删除（子级自动上移）。
class CategoriesManagementScreen extends ConsumerWidget {
  const CategoriesManagementScreen({super.key});

  Widget _buildNewCategory(
      BuildContext context, CategoriesController controller) {
    return SoftGroupCard(
      children: [
        SoftListTile(
          icon: Icons.add,
          title: '新建分类',
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => CategoryEditDialog(controller: controller),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nodes = ref.watch(categoriesControllerProvider);
    final controller = ref.read(categoriesControllerProvider.notifier);
    return nodes.isEmpty
        ? ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _buildNewCategory(context, controller),
              const SizedBox(height: 24),
              const EmptyState(
                icon: Icons.category_outlined,
                title: '暂无分类',
              ),
            ],
          )
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _buildNewCategory(context, controller),
              for (final type in const ['expense', 'income'])
                if (nodes.any((n) => n.category.type == type))
                  SoftGroupCard(
                    title: type == 'expense' ? '支出' : '收入',
                    children: [
                      for (final node
                          in nodes.where((n) => n.category.type == type)) ...[
                        _CategoryTile(node: node, controller: controller),
                        for (final child in node.children)
                          _CategoryTile(
                            node: CategoryNode(child.category, []),
                            controller: controller,
                            indented: true,
                          ),
                      ],
                    ],
                  ),
            ],
          );
  }
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({
    required this.node,
    required this.controller,
    this.indented = false,
  });

  final CategoryNode node;
  final CategoriesController controller;
  final bool indented;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = node.category;
    final messenger = ScaffoldMessenger.of(context);
    return SoftListTile(
      leading: Text(c.icon, style: const TextStyle(fontSize: 20)),
      title: '${c.name}（${c.type == 'expense' ? '支出' : '收入'}）',
      subtitle: c.parentId == null ? null : '子分类',
      padding: indented
          ? const EdgeInsets.only(left: 40, right: 16, top: 11, bottom: 11)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '新建子分类',
            icon: const Icon(Icons.add_box_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CategoryEditDialog(
                controller: controller,
                parent: c,
              ),
            ),
          ),
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CategoryEditDialog(controller: controller, category: c),
            ),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('删除分类'),
                  content: Text(c.parentId == null
                      ? '删除「${c.name}」后其子分类将提升为顶级分类，确定？'
                      : '确定删除「${c.name}」？'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('删除')),
                  ],
                ),
              );
              if (ok == true) {
                try {
                  await controller.delete(c.id);
                  messenger.showSnackBar(
                      SnackBar(content: Text('已删除「${c.name}」')));
                } on StateError catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
          ),
        ],
      ),
    );
  }
}

/// 分类编辑/新建对话框（新建可指定父分类；编辑改名称/图标）。
class CategoryEditDialog extends ConsumerStatefulWidget {
  const CategoryEditDialog({
    super.key,
    required this.controller,
    this.category,
    this.parent,
  });

  final CategoriesController controller;
  final Category? category;
  final Category? parent;

  @override
  ConsumerState<CategoryEditDialog> createState() => _CategoryEditDialogState();
}

class _CategoryEditDialogState extends ConsumerState<CategoryEditDialog> {
  late final bool _isEdit;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _iconCtrl;
  late String _type;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.category != null;
    _nameCtrl = TextEditingController(text: widget.category?.name ?? '');
    _iconCtrl = TextEditingController(text: widget.category?.icon ?? '🏷️');
    _type = widget.category?.type ?? 'expense';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入分类名称')));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _submitting = true);
    try {
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      if (journalId == null) {
        messenger.showSnackBar(
            const SnackBar(content: Text('当前没有账本')));
        return;
      }
      if (_isEdit) {
        await widget.controller.update(
          widget.category!.id,
          name: _nameCtrl.text.trim(),
          icon: _iconCtrl.text.trim().isEmpty ? null : _iconCtrl.text.trim(),
        );
      } else {
        await widget.controller.create(
          journalId: journalId,
          parentId: widget.parent?.id,
          name: _nameCtrl.text.trim(),
          icon: _iconCtrl.text.trim().isEmpty ? '🏷️' : _iconCtrl.text.trim(),
          type: _type,
        );
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
          content: Text(_isEdit ? '分类已更新' : '分类已创建')));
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
      title: Text(_isEdit ? '编辑分类' : '新建分类'),
      content: Form(
        child: SingleChildScrollView(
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
                controller: _iconCtrl,
                decoration:
                    const InputDecoration(labelText: '图标（Emoji，可选）'),
              ),
              if (!_isEdit && widget.parent == null) ...[
                const SizedBox(height: 16),
                PillTabs(
                  items: const ['支出', '收入'],
                  selectedIndex: _type == 'expense' ? 0 : 1,
                  onChanged: (i) => setState(
                      () => _type = i == 0 ? 'expense' : 'income'),
                ),
              ],
              if (widget.parent != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('父分类：${widget.parent!.name}',
                      style: const TextStyle(color: Colors.grey)),
                ),
            ],
          ),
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
