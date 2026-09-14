import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 按钮风格
enum SoftButtonVariant {
  /// 主操作：实心主色
  primary,

  /// 次操作：浅灰底
  secondary,

  /// 危险操作：红淡底 + 红字
  danger,

  /// 文字按钮：无底色，主色字
  ghost,
}

/// 统一按钮：圆角 14、高度 46、可选图标与加载态。
class SoftButton extends StatelessWidget {
  const SoftButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = SoftButtonVariant.primary,
    this.icon,
    this.expand = false,
    this.height = 46,
    this.loading = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final SoftButtonVariant variant;
  final IconData? icon;
  final bool expand;
  final double height;
  final bool loading;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const danger = Color(0xFFD64545);

    final (Color bg, Color fg, Color? border) = switch (variant) {
      SoftButtonVariant.primary => (scheme.primary, Colors.white, null),
      SoftButtonVariant.secondary => (
          AppTokens.surfaceSunk,
          AppTokens.textPrimary,
          null,
        ),
      SoftButtonVariant.danger => (
          danger.withValues(alpha: 0.12),
          danger,
          null,
        ),
      SoftButtonVariant.ghost => (
          Colors.transparent,
          scheme.primary,
          null,
        ),
    };

    final enabled = onPressed != null && !loading;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          )
        else if (icon != null)
          Icon(icon, size: dense ? 17 : 19, color: fg),
        if (loading || icon != null) const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: dense ? 13.5 : 14.5,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          onTap: enabled ? onPressed : null,
          child: Container(
            height: dense ? 38 : height,
            padding: EdgeInsets.symmetric(horizontal: dense ? 14 : 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radiusControl),
              border: border != null ? Border.all(color: border) : null,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}
