import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_depth.dart';
import '../../shared/category_display.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../journals/journals_providers.dart';
import 'categories_controller.dart';
import 'categories_providers.dart';
import 'category_parent_picker_screen.dart';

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
      // 三十期 F10 / I8（D13=A）：去掉默认底部外边距（14），
      // 让「新建分类 ↔ 首条分类」的纵向间距由下方 SizedBox(4) 统一控制。
      margin: EdgeInsets.zero,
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gapPage,
        12,
        AppTokens.gapPage,
        12,
      ),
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
        // 二十九期 F9 / I12：「新建分类」入口由底部 footer 上移到顶部操作区。
        _buildNewCategory(context, controller),
        if (typed.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: EmptyState(
              icon: Icons.category_outlined,
              title: '暂无分类',
            ),
          )
        else
          // 三十一期 F4（D8=A）：分类行收进分组圆角容器（复用 SoftGroupCard）。
          // 与上方「新建分类」的间距由卡片自身 4px 内边距提供（保持 F10「=4」口径）。
          SoftGroupCard(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final id = row.node.category.id;
                final hasChildren = row.node.children.isNotEmpty;
                return Column(
                  key: ValueKey<int>(id),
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
                    _CategoryTile(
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
                    ),
                  ],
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
                    showAppToast(context, '只能在同级分类之间调整顺序');
                    return;
                  }
                } else if (targetParentId != moved.parentId) {
                  showAppToast(context, '只能在同级分类之间调整顺序');
                  return;
                }
                final oldInSiblings = sameParent.indexWhere(
                    (r) => r.node.category.id == moved.node.category.id);
                var newInSiblings = oldInSiblings;
                if (newIndex < rows.length) {
                  newInSiblings = sameParent.indexWhere((r) =>
                      r.node.category.id == rows[newIndex].node.category.id);
                  if (newInSiblings < 0) newInSiblings = sameParent.length - 1;
                } else {
                  newInSiblings = sameParent.length - 1;
                }
                final ids = sameParent.map((r) => r.node.category.id).toList();
                final id = ids.removeAt(oldInSiblings);
                ids.insert(newInSiblings.clamp(0, ids.length), id);
                controller.reorderSiblings(moved.parentId, ids);
              },
            ),
          ),
      ],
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
                showAppToast(context, maxCategoryDepthMessage);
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
                  if (context.mounted) { showAppToast(context, '已删除「${c.name}」'); }
                } on StateError catch (e) {
                  if (context.mounted) { showAppToast(context, e.message); }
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

  /// 用户是否手动选过图标：一旦选过，父级变化不再自动覆盖（F9/D11）。
  bool _iconTouched = false;

  /// 当前选定的父分类 id；`null` = 无（顶级分类）。
  int? _parentId;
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
    // 编辑 → 原父级；长按新建子分类 → 预置父级；普通新建 → 顶级。
    _parentId = widget.category?.parentId ?? widget.parent?.id;
    // 新建子分类：图标默认跟随父分类（用户手动改过则以手动为准）；
    // 编辑已有分类**不**自动改图标（F9/D11）。
    if (_isEdit) {
      _iconTouched = true;
    } else if (widget.parent != null) {
      _pickedIcon = widget.parent!.icon;
    }
  }

  /// 按 id 在分类树中查图标（用于父级变化时跟随）。
  String? _iconOf(int? categoryId) {
    if (categoryId == null) return null;
    final nodes = ref.read(categoriesControllerProvider);
    for (final node in _flattenNodes(nodes)) {
      if (node.category.id == categoryId) return node.category.icon;
    }
    return null;
  }

  Iterable<CategoryNode> _flattenNodes(List<CategoryNode> nodes) sync* {
    for (final n in nodes) {
      yield n;
      yield* _flattenNodes(n.children);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  /// 打开平铺全层级父级选择页（只列同类型 + 「无（顶级分类）」）。
  Future<void> _pickParent() async {
    final result = await Navigator.of(context).push<ParentSelection>(
      MaterialPageRoute(
        builder: (_) => CategoryParentPickerScreen(
          type: _type,
          selectedId: _parentId,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _parentId = result.parentId;
        // 新建且用户未手动改图标 → 跟随所选父级图标（顶级则回默认）。
        if (!_isEdit && !_iconTouched) {
          _pickedIcon = _iconOf(result.parentId);
        }
      });
    }
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      showAppToast(context, '请输入分类名称');
      return;
    }
    setState(() => _submitting = true);
    try {
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      if (journalId == null) {
        showAppToast(context, '当前没有账本');
        return;
      }
      if (_isEdit) {
        await widget.controller.update(
          widget.category!.id,
          name: _nameCtrl.text.trim(),
          icon: _pickedIcon,
        );
        if (_parentId != widget.category!.parentId) {
          await widget.controller.moveToParent(widget.category!.id, _parentId);
        }
      } else {
        // 新建时先按实际深度校验所选父级（第 3 级下不可再建）。
        final parentId = _parentId;
        final canAdd = parentId == null ||
            await widget.controller.canAddChildTo(parentId);
        if (!mounted) return;
        if (!canAdd) {
          showAppToast(context, maxCategoryDepthMessage);
          return;
        }
        await widget.controller.create(
          journalId: journalId,
          parentId: _parentId,
          name: _nameCtrl.text.trim(),
          icon: _pickedIcon ?? 'material:category',
          type: _type,
        );
      }
      if (mounted) Navigator.of(context).pop();
      if (mounted) { showAppToast(context, _isEdit ? '分类已更新' : '分类已创建'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } catch (e) {
      if (mounted) { showAppToast(context, '保存失败：$e'); }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 「父级分类」选择行：显示当前父级完整路径名或「无（顶级分类）」。
  Widget _buildParentField(String parentLabel) {
    return InkWell(
      onTap: _submitting ? null : _pickParent,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: '父级分类',
          suffixIcon: Icon(Icons.chevron_right, size: 20),
        ),
        child: Text(
          parentLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pathNames =
        buildCategoryPathNames(ref.watch(categoriesControllerProvider));
    final parentLabel = _parentId == null
        ? '无（顶级分类）'
        : (categoryPathNameOf(pathNames, _parentId) ?? '未知分类');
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
                onChanged: (v) => setState(() {
                  _pickedIcon = v;
                  _iconTouched = true;
                }),
              ),
              const SizedBox(height: 16),
              _buildParentField(parentLabel),
              if (!_isEdit && widget.parent == null) ...[
                const SizedBox(height: 16),
                PillTabs(
                  items: const ['支出', '收入'],
                  selectedIndex: _type == 'expense' ? 0 : 1,
                  onChanged: (i) => setState(() {
                    _type = i == 0 ? 'expense' : 'income';
                    // 类型一变，已选父级可能异类型，清空重选。
                    _parentId = null;
                    // 顶级新建：回到默认分类图标（用户手动改过则保留）。
                    if (!_iconTouched) _pickedIcon = null;
                  }),
                ),
              ],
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
