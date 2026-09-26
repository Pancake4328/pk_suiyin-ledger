import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../icons/app_icons.dart';
import 'account_face_strip.dart';

/// 账户卡面行（三十一期 F3 / D5=A、D6=A）：**记一笔账户选择行与资产页账户条目
/// 共用同一实现**，从而长宽比、图标尺寸、内边距、卡面横条与遮罩天然一致。
///
/// - 有 [strip]：以卡面横条铺满行背景并叠 [opacity] 遮罩（无则默认底色）；
/// - 左侧 40×40 图标色块；标题单行省略；
/// - [selected] 时标题用主色并在尾部显示勾；[trailing] 用于资产页展示余额；
/// - [borderRadius] 默认 [AppTokens.radiusControl]（弹层内圆角行）；放入分组卡片
///   时可传 `BorderRadius.zero`，由外层卡片统一裁圆角。
class AccountCardRow extends StatelessWidget {
  const AccountCardRow({
    super.key,
    required this.icon,
    required this.name,
    this.strip,
    this.opacity,
    this.selected = false,
    this.trailing,
    this.onTap,
    this.backgroundColor = AppTokens.surfaceSunk,
    this.borderRadius,
  });

  /// 账户图标（`StoredIcon` 口径）。
  final String icon;

  /// 账户名（资产页可自行拼接「（停用）」等后缀）。
  final String name;

  /// 卡面横条（null = 无卡面，用 [backgroundColor] 默认底色）。
  final Uint8List? strip;

  /// 卡面遮罩不透明度 0–100（见 [faceStripMaskOpacity]）。
  final int? opacity;

  final bool selected;

  /// 尾部自定义内容（资产页余额）；与 [selected] 的勾互斥（[trailing] 优先）。
  final Widget? trailing;

  final VoidCallback? onTap;

  /// 无卡面时的默认底色。
  final Color backgroundColor;

  /// 行圆角；null = [AppTokens.radiusControl]。
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final hasStrip = strip != null;
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: hasStrip ? Colors.transparent : backgroundColor,
      borderRadius: borderRadius ?? BorderRadius.circular(AppTokens.radiusControl),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (hasStrip)
              Positioned.fill(
                child: AccountFaceStrip(
                  strip: strip,
                  opacity: faceStripMaskOpacity(opacity),
                ),
              ),
            Padding(
              // D13：内部左右内边距收紧（10），上下留白加大（16）。
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: StoredIcon(
                      icon,
                      size: 20,
                      fallback: AppIcons.fallbackAccount,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // 以主题样式为基底（保留字体族），避免裸 TextStyle 丢字体。
                      style: (Theme.of(context).textTheme.titleMedium ??
                              const TextStyle())
                          .copyWith(
                        fontSize: 15,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? primary : AppTokens.textPrimary,
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ] else if (selected)
                    Icon(Icons.check, size: 20, color: primary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
