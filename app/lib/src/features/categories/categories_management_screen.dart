import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_depth.dart';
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
            builder: (_) => CategoryEditDialog(
              controller: controller,
              initialType: _type,
            ),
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
    final rows = _visibleRows(typed);
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        12,
        AppTokens.gapPage,
        12,
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillTabs(
            items: const ['支出', '收入'],
            selectedIndex: _typeIndex,
            onChanged: (i) => setState(() {
              _typeIndex = i;
              _expandedIds.clear();
            }),
          ),
          const SizedBox(height: 12),
          if (typed.isEmpty)
            const EmptyState(
              icon: Icons.category_outlined,
              title: '暂无分类',
            ),
        ],
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: _buildNewCategory(context, controller),
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        final id = row.node.category.id;
        final hasChildren = row.node.children.isNotEmpty;
        return _CategoryTile(
          key: ValueKey<int>(id),
          node: row.node,
          controller: controller,
          depth: row.depth,
          dragIndex: index,
          expandable: hasChildren,
          expanded: _expandedIds.contains(id),
          onToggle: hasChildren
              ? () => setState(() {
                    if (_expandedIds.contains(id)) {
                      _expandedIds.remove(id);
                    } else {
                      _expandedIds.add(id);
                    }
                  })
              : null,
        );
      },
      onReorderItem: (oldIndex, newIndex) {
        final moved = rows[oldIndex];
        final targetParentId =
            newIndex < rows.length ? rows[newIndex].parentId : null;
        final sameParent =
            rows.where((r) => r.parentId == moved.parentId).toList();
        if (newIndex >= rows.length) {
          if (rows.isEmpty || rows.last.parentId != moved.parentId) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('只能在同级分类之间调整顺序')),
            );
            return;
          }
        } else if (targetParentId != moved.parentId) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('只能在同级分类之间调整顺序')),
          );
          return;
        }
        final oldInSiblings = sameParent.indexWhere(
            (r) => r.node.category.id == moved.node.category.id);
        var newInSiblings = oldInSiblings;
        if (newIndex < rows.length) {
          newInSiblings = sameParent.indexWhere(
              (r) => r.node.category.id == rows[newIndex].node.category.id);
          if (newInSiblings < 0) newInSiblings = sameParent.length - 1;
        } else {
          newInSiblings = sameParent.length - 1;
        }
        final ids = sameParent.map((r) => r.node.category.id).toList();
        final id = ids.removeAt(oldInSiblings);
        ids.insert(newInSiblings.clamp(0, ids.length), id);
        controller.reorderSiblings(moved.parentId, ids);
      },
    );
  }

  /// 扁平化当前可见行：每个顶级节点一行，其已展开的子节点紧随其后、
  /// depth 逐级 +1；[parentId] 为该行所属父级（顶级为 null）。
  List<_CategoryRow> _visibleRows(List<CategoryNode> nodes) {
    final rows = <_CategoryRow>[];
    void walk(List<CategoryNode> level, int depth, int? parentId) {
      for (final node in level) {
        rows.add(_CategoryRow(node: node, depth: depth, parentId: parentId));
        if (node.children.isNotEmpty &&
            _expandedIds.contains(node.category.id)) {
          walk(node.children, depth + 1, node.category.id);
        }
      }
    }

    walk(nodes, 0, null);
    return rows;
  }
}

/// 扁平化后的一行：节点、缩进层级与所属父级（用于同级拖拽校验）。
class _CategoryRow {
  const _CategoryRow({
    required this.node,
    required this.depth,
    required this.parentId,
  });

  final CategoryNode node;
  final int depth;
  final int? parentId;
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({
    super.key,
    required this.node,
    required this.controller,
    required this.dragIndex,
    this.depth = 0,
    this.expandable = false,
    this.expanded = false,
    this.onToggle,
  });

  final CategoryNode node;
  final CategoriesController controller;
  final int dragIndex;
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
        width: 38,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              child: expandable
                  ? IconButton(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: expanded ? '折叠子分类' : '展开子分类',
                      icon: Icon(
                        expanded ? Icons.expand_more : Icons.chevron_right,
                        size: 16,
                      ),
                      onPressed: onToggle,
                    )
                  : null,
            ),
            StoredIcon(c.icon, size: 16, fallback: AppIcons.fallbackCategory),
          ],
        ),
      ),
      title: '${c.name}（${c.type == 'expense' ? '支出' : '收入'}）',
      subtitle: depth == 0 ? null : '第 ${depth + 1} 级',
      padding: EdgeInsets.only(
        left: 16 + 14.0 * (depth > 3 ? 3 : depth),
        right: 16,
        top: 11,
        bottom: 11,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '新建子分类',
            iconSize: 18,
            icon: const Icon(Icons.add_box_outlined),
            onPressed: () {
              // 二十四期 I2：最多三级，第 3 级下不可再建子分类。
              if (!canCreateChildAtDepth(depth + 1)) {
                messenger.showSnackBar(
                    const SnackBar(content: Text(maxCategoryDepthMessage)));
                return;
              }
              showDialog<void>(
                context: context,
                builder: (_) => CategoryEditDialog(
                  controller: controller,
                  parent: c,
                  initialType: c.type,
                ),
              );
            },
          ),
          IconButton(
            tooltip: '编辑',
            iconSize: 18,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CategoryEditDialog(controller: controller, category: c),
            ),
          ),
          IconButton(
            tooltip: '删除',
            iconSize: 18,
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
          ReorderableDragStartListener(
            index: dragIndex,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: Icon(Icons.drag_handle, size: 16),
            ),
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
    this.initialType,
  });

  final CategoriesController controller;
  final Category? category;
  final Category? parent;

  /// 新建时的预置类型（编辑时忽略，以被编辑分类的 type 为准）。
  final String? initialType;

  /// 初始类型决策：编辑态以被编辑分类的 type 为准；新建态用预置类型；兜底 expense。
  static String resolveInitialType({
    Category? category,
    String? initialType,
  }) =>
      category?.type ?? initialType ?? 'expense';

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
    _type = CategoryEditDialog.resolveInitialType(
      category: widget.category,
      initialType: widget.initialType,
    );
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
