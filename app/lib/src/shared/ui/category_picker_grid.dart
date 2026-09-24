import 'package:flutter/material.dart';

import '../category_display.dart';
import '../icons/app_icons.dart';

/// 分类平铺小卡片（三列网格用）：点击=选中，长按=可选动作（如建子分类）。
///
/// 从记账页分类步抽出（二十五期 F5），记账页与编辑页分类选择次页共用，
/// 避免两处各写一份平行实现。
class CategoryGridTile extends StatelessWidget {
  const CategoryGridTile({
    super.key,
    required this.label,
    this.storedIcon,
    this.icon,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final String? storedIcon;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.12)
          : scheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            children: [
              if (storedIcon != null)
                StoredIcon(
                  storedIcon!,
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
            ],
          ),
        ),
      ),
    );
  }
}

/// 分类平铺网格：一次性平铺全部层级（DFS：父紧跟其后、同级保序），
/// 三列等分、格子文字用完整路径名。
///
/// [items] 由 [flattenCategoryTree] 产出；[newTileBuilder] 可在末尾附加
/// 「新建分类」等入口（回调提供统一 [tileWidth]）。
class CategoryPickerGrid extends StatelessWidget {
  const CategoryPickerGrid({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onPick,
    this.onLongPress,
    this.leadingTileBuilder,
    this.newTileBuilder,
  });

  final List<FlatCategoryItem> items;
  final int? selectedId;
  final ValueChanged<FlatCategoryItem> onPick;
  final ValueChanged<FlatCategoryItem>? onLongPress;

  /// 开头附加格子（如选父级时的「无（顶级分类）」），宽度与分类格子一致。
  final Widget Function(double tileWidth)? leadingTileBuilder;

  /// 末尾附加格子（如「新建分类」），宽度与分类格子一致。
  final Widget Function(double tileWidth)? newTileBuilder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const columns = 3;
        const spacing = 8.0;
        final tileWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            if (leadingTileBuilder != null) leadingTileBuilder!(tileWidth),
            for (final item in items)
              SizedBox(
                width: tileWidth,
                child: CategoryGridTile(
                  label: item.pathName,
                  storedIcon: item.node.category.icon,
                  selected: selectedId == item.node.category.id,
                  onTap: () => onPick(item),
                  onLongPress:
                      onLongPress == null ? null : () => onLongPress!(item),
                ),
              ),
            if (newTileBuilder != null) newTileBuilder!(tileWidth),
          ],
        );
      },
    );
  }
}
