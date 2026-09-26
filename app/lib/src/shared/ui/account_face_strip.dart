import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 设置卡面时的浅色图片建议文案（三十二期 F4 / D7=A）。
///
/// 深色图片叠遮罩后观感差，**设置卡面的流程各页共用同一句**，避免文案漂移。
const String lightFaceAdvice = '建议使用浅色图片作为卡面（深色图片显示效果不佳）';

/// 行遮罩默认不透明度（[AccountFaceStrip] 未显式设定时）。
///
/// 与账户页浅色卡面遮罩建议下限 `lightFaceMinMaskOpacity = 72` 同一口径，
/// 保证「未设置的账户」仍可读。
const int faceStripDefaultMaskOpacity = 72;

/// 卡面横条的**统一遮罩取值入口**（三十一期 F2 / D4=A）。
///
/// 语义（沿用三十期 F6 / 二十八期 D6）：
/// - `0` = 不叠遮罩（图片原样）；
/// - `100` = 遮罩最浓；
/// - `null`（未设置）= 浅色可读下限 [faceStripDefaultMaskOpacity]。
///
/// 记一笔账户选择、资产页账户条目、编辑页账户选择**三处共用本函数**，
/// 杜绝各自写死遮罩不透明度导致不同步。
int faceStripMaskOpacity(int? cardFaceOpacity) =>
    (cardFaceOpacity ?? faceStripDefaultMaskOpacity).clamp(0, 100);

/// 卡面横条遮罩色：按不透明度叠加的浅色蒙层（保证深色文字/图标可读）。
Color faceStripMaskColor(int opacity) =>
    AppTokens.surface.withValues(alpha: opacity.clamp(0, 100) / 100.0);

/// 账户「卡面横条 + 按 [opacity] 渲染的遮罩」共享背景（三十一期 F2）。
///
/// - [strip] 为 null（无卡面）= 不渲染任何内容，调用方保留默认底色；
/// - [opacity] 为 0–100（由 [faceStripMaskOpacity] 解析后传入）；
/// - 铺满父容器（通常放在 `Positioned.fill` 内）。
///
/// [AccountPickerRow] 与资产页账户条目共用本组件，禁止再各自实现一套。
class AccountFaceStrip extends StatelessWidget {
  const AccountFaceStrip({
    super.key,
    required this.strip,
    required this.opacity,
  });

  final Uint8List? strip;

  /// 遮罩不透明度 0–100（0 = 原样，100 = 最浓）。
  final int opacity;

  @override
  Widget build(BuildContext context) {
    final bytes = strip;
    if (bytes == null) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: faceStripMaskColor(opacity)),
        ),
      ],
    );
  }
}
