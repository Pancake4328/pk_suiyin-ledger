import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 通用列表行：图标色块 + 标题/副标 + 尾部数值或箭头。
///
/// 最小行高 56，符合分组列表的点击与视觉习惯；组内分割线由 SoftGroupCard 负责。
class SoftListTile extends StatelessWidget {
  const SoftListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.leading,
    this.trailing,
    this.trailingText,
    this.trailingTextColor,
    this.onTap,
    this.onLongPress,
    this.showChevron = false,
    this.dense = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// 图标色块主色（默认取主题主色）；色块底色为该色 12% 淡底
  final Color? iconColor;

  /// 完全自定义前导（优先于 icon）
  final Widget? leading;

  /// 完全自定义尾部（优先于 trailingText/chevron）
  final Widget? trailing;

  /// 尾部数值文本
  final String? trailingText;
  final Color? trailingTextColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool showChevron;
  final bool dense;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = iconColor ?? scheme.primary;

    Widget? leadingWidget = leading;
    if (leadingWidget == null && icon != null) {
      final box = dense ? 34.0 : 40.0;
      leadingWidget = Container(
        width: box,
        height: box,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(dense ? 10 : 12),
        ),
        child: Icon(
          icon,
          size: dense ? 18 : 20,
          color: accent,
        ),
      );
    }

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: BoxConstraints(minHeight: dense ? 46 : 56),
        padding: padding,
        child: Row(
          children: [
            if (leadingWidget != null) ...[
              leadingWidget,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: dense
                          ? AppTokens.fontTileTitleDense
                          : AppTokens.fontTileTitle,
                      fontWeight: FontWeight.w500,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppTokens.fontTileSubtitle,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else ...[
              if (trailingText != null)
                Text(
                  trailingText!,
                  style: TextStyle(
                    fontSize: AppTokens.fontTrailingValue,
                    fontWeight: FontWeight.w600,
                    color: trailingTextColor ?? AppTokens.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (showChevron) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: AppTokens.textTertiary,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
