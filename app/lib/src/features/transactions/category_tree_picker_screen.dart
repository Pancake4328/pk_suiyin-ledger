import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/category_depth.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/category_name_dialog.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';

/// 按层级路径取出当前层的节点：
/// [roots] 是顶级节点列表，[pathIds] 是从顶级到当前层**祖先**的 id 序列。
/// 路径中任一段不存在（或指向叶节点）时返回空列表。
List<CategoryNode> categoryLevelAt(
  List<CategoryNode> roots,
  List<int> pathIds,
) {
  var level = roots;
  for (final id in pathIds) {
    CategoryNode? found;
    for (final node in level) {
      if (node.category.id == id) {
        found = node;
        break;
      }
    }
    if (found == null) return const <CategoryNode>[];
    level = found.children;
  }
  return level;
}

/// 沿 [pathIds] 走到底，返回该路径末端的节点；[pathIds] 为空时返回 null。
CategoryNode? categoryNodeAt(List<CategoryNode> roots, List<int> pathIds) {
  CategoryNode? current;
  var level = roots;
  for (final id in pathIds) {
    final index = level.indexWhere((n) => n.category.id == id);
    if (index < 0) return null;
    current = level[index];
    level = current.children;
  }
  return current;
}

/// 分类逐级选择页：只显示当前层级，点击「有子级」的分类进入下一层，
/// 点击「无子级」（末级）分类即选中并返回该分类 id。
///
/// 层级不设上限（一级 → 二级 → 三级 → … 后续同理）。
class CategoryTreePickerScreen extends ConsumerStatefulWidget {
  const CategoryTreePickerScreen({
    super.key,
    required this.roots,
    required this.title,
  });

  /// 已按类型（支出/收入）过滤后的顶级分类节点。
  final List<CategoryNode> roots;

  /// 页面标题，如「选择支出分类」。
  final String title;

  @override
  ConsumerState<CategoryTreePickerScreen> createState() =>
      _CategoryTreePickerScreenState();
}

class _CategoryTreePickerScreenState
    extends ConsumerState<CategoryTreePickerScreen> {
  /// 已进入的层级路径（从顶级到当前层的祖先 id 列表）。
  final List<int> _pathIds = <int>[];
  final List<String> _pathNames = <String>[];

  /// 当前层的节点列表。
  List<CategoryNode> get _level => categoryLevelAt(widget.roots, _pathIds);

  void _enter(CategoryNode node) {
    setState(() {
      _pathIds.add(node.category.id);
      _pathNames.add(node.category.name);
    });
  }

  void _upOneLevel() {
    if (_pathIds.isEmpty) return;
    setState(() {
      _pathIds.removeLast();
      _pathNames.removeLast();
    });
  }

  void _jumpTo(int depth) {
    setState(() {
      _pathIds.removeRange(depth, _pathIds.length);
      _pathNames.removeRange(depth, _pathNames.length);
    });
  }

  /// 在当前层级新建分类（父级 = 当前路径末端；顶级时新建顶级分类），
  /// 创建成功后直接选中并返回该分类 id。
  Future<void> _createHere() async {
    // 二十四期 I2：最多三级，当前处于第 3 级时不可再在其下新建子分类。
    if (!canCreateChildAtDepth(_pathIds.length)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(maxCategoryDepthMessage)));
      return;
    }
    final parentId = _pathIds.isEmpty ? null : _pathIds.last;
    final name = await showCategoryNameDialog(
      context: context,
      isSubCategory: parentId != null,
    );
    if (name == null || !mounted) return;

    final level = _level;
    final type = level.isNotEmpty
        ? level.first.category.type
        : widget.roots.first.category.type;
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) return;
    final controller = ref.read(categoriesControllerProvider.notifier);
    final created = await controller.create(
      journalId: journalId,
      parentId: parentId,
      name: name,
      type: type,
    );
    if (!mounted) return;
    Navigator.of(context).pop(created.id); // 创建后直接选中
  }

  @override
  Widget build(BuildContext context) {
    final level = _level;
    final currentParent = categoryNodeAt(widget.roots, _pathIds);
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: _pathIds.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _upOneLevel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _pathNames.isEmpty ? widget.title : _pathNames.last,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (_pathIds.isEmpty) {
                Navigator.of(context).pop();
              } else {
                _upOneLevel();
              }
            },
          ),
        ),
        body: Column(
          children: [
            if (_pathNames.isNotEmpty) _buildBreadcrumb(scheme),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.gapPage,
                  8,
                  AppTokens.gapPage,
                  24,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const columns = 3;
                    const spacing = 8.0;
                    final tileWidth =
                        (constraints.maxWidth - spacing * (columns - 1)) /
                            columns;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (level.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text('该层级暂无分类'),
                          ),
                        Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            // 首张卡片：当前层级的一级分类自身（点击即选中本级）。
                            // 顶级层（pathIds 为空）不显示，保持决策 D4。
                            if (currentParent != null)
                              SizedBox(
                                width: tileWidth,
                                child: _levelTile(
                                  label: currentParent.category.name,
                                  storedIcon: currentParent.category.icon,
                                  hasChildren: false,
                                  selected: true,
                                  badge: '本级',
                                  onTap: () => Navigator.of(context).pop(
                                    currentParent.category.id,
                                  ),
                                ),
                              ),
                            for (final node in level)
                              SizedBox(
                                width: tileWidth,
                                child: _levelTile(
                                  label: node.category.name,
                                  storedIcon: node.category.icon,
                                  hasChildren: node.children.isNotEmpty,
                                  selected: false,
                                  onTap: () {
                                    if (node.children.isNotEmpty) {
                                      _enter(node);
                                    } else {
                                      Navigator.of(
                                        context,
                                      ).pop(node.category.id);
                                    }
                                  },
                                ),
                              ),
                            // 末尾「新建分类」卡片（在当前层级下新建）。
                            SizedBox(
                              width: tileWidth,
                              child: _levelTile(
                                label: '新建分类',
                                icon: Icons.add_circle_outline,
                                hasChildren: false,
                                selected: false,
                                onTap: _createHere,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 分类层级小卡片，视觉与记账页一级分类的 `_levelTile` 对齐。
  /// [badge] 用于首张「本级」卡片的小标签；名称最多 2 行并省略。
  Widget _levelTile({
    required String label,
    String? storedIcon,
    IconData? icon,
    required bool hasChildren,
    required bool selected,
    required VoidCallback onTap,
    String? badge,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.12)
          : scheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            children: [
              if (storedIcon != null)
                StoredIcon(
                  storedIcon,
                  size: 22,
                  fallback: AppIcons.fallbackCategory,
                )
              else
                Icon(icon, size: 22, color: scheme.primary),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
              ),
              if (badge != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    badge,
                    style: TextStyle(fontSize: 11, color: scheme.primary),
                  ),
                ),
              if (hasChildren)
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBreadcrumb(ColorScheme scheme) {
    final children = <Widget>[
      _crumb('全部', onTap: () => _jumpTo(0), scheme: scheme),
    ];
    for (var i = 0; i < _pathNames.length; i++) {
      children.add(
        Icon(Icons.chevron_right, size: 16, color: scheme.onSurfaceVariant),
      );
      children.add(
        _crumb(
          _pathNames[i],
          onTap: i == _pathNames.length - 1 ? null : () => _jumpTo(i + 1),
          scheme: scheme,
          current: i == _pathNames.length - 1,
        ),
      );
    }
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.gapPage),
        children: children,
      ),
    );
  }

  Widget _crumb(
    String text, {
    required ColorScheme scheme,
    VoidCallback? onTap,
    bool current = false,
  }) {
    return Center(
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: current ? scheme.primary : scheme.onSurfaceVariant,
        ),
        child: Text(text, style: const TextStyle(fontSize: 13)),
      ),
    );
  }
}
