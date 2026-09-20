import 'package:flutter/material.dart';

import '../../shared/icons/app_icons.dart';
import '../categories/categories_controller.dart';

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

/// 分类逐级选择页：只显示当前层级，点击「有子级」的分类进入下一层，
/// 点击「无子级」（末级）分类即选中并返回该分类 id。
///
/// 层级不设上限（一级 → 二级 → 三级 → … 后续同理）。
class CategoryTreePickerScreen extends StatefulWidget {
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
  State<CategoryTreePickerScreen> createState() =>
      _CategoryTreePickerScreenState();
}

class _CategoryTreePickerScreenState extends State<CategoryTreePickerScreen> {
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

  @override
  Widget build(BuildContext context) {
    final level = _level;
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
            if (level.isEmpty)
              const Expanded(
                child: Center(child: Text('该层级暂无分类')),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  itemCount: level.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final node = level[i];
                    final hasChildren = node.children.isNotEmpty;
                    return Material(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          if (hasChildren) {
                            _enter(node);
                          } else {
                            Navigator.of(context).pop(node.category.id);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 38,
                                height: 38,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: StoredIcon(
                                      node.category.icon,
                                      size: 20,
                                      fallback: AppIcons.fallbackCategory,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  node.category.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (hasChildren)
                                Row(
                                  children: [
                                    Text(
                                      '${node.children.length}',
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ],
                                )
                              else
                                Icon(
                                  Icons.check_circle_outline,
                                  size: 20,
                                  color: scheme.outline,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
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
        padding: const EdgeInsets.symmetric(horizontal: 12),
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
