import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 胶囊标签 / 筛选片：未选浅灰底，选中主色淡底 + 主色描边与文字。
class TagPill extends StatelessWidget {
  const TagPill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.dotColor,
    this.icon,
    this.leading,
    this.dense = false,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 左侧色点（分类/账户语义色）
  final Color? dotColor;
  final IconData? icon;

  /// 左侧自定义图标（分类/账户内置图标）
  final Widget? leading;
  final bool dense;

  /// 禁用态（三十五期 F1：分类已被同周期预算占用时灰显不可点）。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = !enabled
        ? AppTokens.surfaceSunk
        : selected
        ? scheme.primary.withValues(alpha: 0.12)
        : AppTokens.surfaceSunk;
    final fg = !enabled
        ? AppTokens.textTertiary
        : (selected ? scheme.primary : AppTokens.textSecondary);

    final pill = Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: enabled ? onTap : null,
        onLongPress: enabled ? onLongPress : null,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 10 : 13,
            vertical: dense ? 5 : 7,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.4)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 5),
              ],
              if (icon != null) ...[
                Icon(icon, size: dense ? 13 : 15, color: fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: dense ? 12 : 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return enabled ? pill : Opacity(opacity: 0.45, child: pill);
  }
}
