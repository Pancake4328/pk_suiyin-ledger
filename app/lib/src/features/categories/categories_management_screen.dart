import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../journals/journals_providers.dart';
import 'categories_controller.dart';
import 'categories_providers.dart';

/// 分类管理页：两级分类树（顶级/子级），新建（顶级/子级）、编辑（名称/图标）、删除（子级自动上移）。
///
/// 顶部「支出 / 收入」PillTabs 切换，仅展示当前类型的分类。
class CategoriesManagementScreen extends ConsumerStatefulWidget {
  const CategoriesManagementScreen({super.key});

  @override
  ConsumerState<CategoriesManagementScreen> createState() =>
      _CategoriesManagementScreenState();
}

class _CategoriesManagementScreenState
    extends ConsumerState<CategoriesManagementScreen> {
  int _typeIndex = 0;

  /// 已展开的分类节点 id（默认不展开：用户需要时手动点开）。
  final Set<int> _expandedIds = <int>{};

  /// 收集一棵分类树中的全部节点 id（用于「全部展开」）。
  void _collectIds(List<CategoryNode> nodes, Set<int> out) {
    for (final node in nodes) {
      out.add(node.category.id);
      _collectIds(node.children, out);
    }
  }

  String get _type => _typeIndex == 0 ? 'expense' : 'income';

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
  Widget build(BuildContext context) {
    final nodes = ref.watch(categoriesControllerProvider);
    final controller = ref.read(categoriesControllerProvider.notifier);
    final typed = nodes.where((n) => n.category.type == _type).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        12,
        AppTokens.gapPage,
        12,
      ),
      children: [
        _buildNewCategory(context, controller),
        const SizedBox(height: 8),
        PillTabs(
          items: const ['支出', '收入'],
          selectedIndex: _typeIndex,
          onChanged: (i) => setState(() {
            _typeIndex = i;
            _expandedIds.clear();
          }),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() {
              if (_expandedIds.isEmpty) {
                final all = <int>{};
                _collectIds(typed, all);
                _expandedIds.addAll(all);
              } else {
                _expandedIds.clear();
              }
            }),
            icon: Icon(
              _expandedIds.isEmpty ? Icons.unfold_more : Icons.unfold_less,
              size: 18,
            ),
            label: Text(_expandedIds.isEmpty ? '全部展开' : '全部折叠'),
          ),
        ),
        const SizedBox(height: 12),
        if (typed.isEmpty)
          const EmptyState(
            icon: Icons.category_outlined,
            title: '暂无分类',
          )
        else
          SoftGroupCard(
            children: [
              for (final node in typed)
                ..._buildCategoryRows([node], 0, controller),
            ],
          ),
      ],
    );
  }

  /// 递归生成分类行；[expandedIds] 中未出现的节点保持折叠。
  List<Widget> _buildCategoryRows(
    List<CategoryNode> nodes,
    int depth,
    CategoriesController controller,
  ) {
    final rows = <Widget>[];
    for (final node in nodes) {
      final id = node.category.id;
      final hasChildren = node.children.isNotEmpty;
      final expanded = _expandedIds.contains(id);
      rows.add(
        _CategoryTile(
          node: node,
          controller: controller,
          depth: depth,
          expandable: hasChildren,
          expanded: expanded,
          onToggle: hasChildren
              ? () => setState(() {
                    if (expanded) {
                      _expandedIds.remove(id);
                    } else {
                      _expandedIds.add(id);
                    }
                  })
              : null,
        ),
      );
      if (hasChildren && expanded) {
        rows.addAll(_buildCategoryRows(node.children, depth + 1, controller));
      }
    }
    return rows;
  }
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({
    required this.node,
    required this.controller,
    this.depth = 0,
    this.expandable = false,
    this.expanded = false,
    this.onToggle,
  });

  final CategoryNode node;
  final CategoriesController controller;
  final int depth;
  final bool expandable;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = node.category;
    final messenger = ScaffoldMessenger.of(context);
    return SoftListTile(
      onTap: expandable ? onToggle : null,
      leading: SizedBox(
        width: 52,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              child: expandable
                  ? IconButton(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: expanded ? '折叠子分类' : '展开子分类',
                      icon: Icon(
                        expanded ? Icons.expand_more : Icons.chevron_right,
                        size: 20,
                      ),
                      onPressed: onToggle,
                    )
                  : null,
            ),
            StoredIcon(c.icon, size: 20, fallback: AppIcons.fallbackCategory),
          ],
        ),
      ),
      title: '${c.name}（${c.type == 'expense' ? '支出' : '收入'}）',
      subtitle: depth == 0 ? null : '第 ${depth + 1} 级',
      padding: EdgeInsets.only(
        left: 16 + 22.0 * (depth > 3 ? 3 : depth),
        right: 16,
        top: 11,
        bottom: 11,
      ),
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
                  content: Text(
                    node.children.isEmpty
                        ? '确定删除「${c.name}」？'
                        : '该分类下有 ${node.children.length} 个子分类，请先处理子分类后再删除。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: node.children.isEmpty
                          ? () async {
                              Navigator.of(ctx).pop(true);
                            }
                          : null,
                      child: const Text('删除'),
                    ),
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
  String? _pickedIcon;
  late String _type;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.category != null;
    _nameCtrl = TextEditingController(text: widget.category?.name ?? '');
    _pickedIcon = widget.category?.icon;
    _type = widget.category?.type ?? 'expense';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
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
          icon: _pickedIcon,
        );
      } else {
        await widget.controller.create(
          journalId: journalId,
          parentId: widget.parent?.id,
          name: _nameCtrl.text.trim(),
          icon: _pickedIcon ?? 'material:category',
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
              IconPickerField(
                value: _pickedIcon,
                fallback: AppIcons.fallbackCategory,
                onChanged: (v) => setState(() => _pickedIcon = v),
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
