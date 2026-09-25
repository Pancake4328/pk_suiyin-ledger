import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import 'accounts_controller.dart';

/// 银行卡比例（真实卡 85.60 × 53.98 mm ≈ 1.586:1，二十八期 F2 D5=A）。
///
/// 用于**卡面裁剪取景框**与裁剪输出（见 `card_face_crop_screen.dart`），
/// 二十九期 F3 刻意保持该裁剪比例不变。
const double bankCardAspectRatio = 1.586;

/// 账户**卡片展示**比例（二十九期 F3 / D2=A）：由银行卡 1.586 收窄至 1.45，
/// 观感更协调。仅影响详情页卡片的显示宽高比，**不改裁剪与存储**。
const double accountCardAspectRatio = 1.45;

/// 亮度分界：平均亮度低于该值视为「深色卡面」，用白字 + 深色遮罩。
const double darkFaceLuminanceThreshold = 0.55;

/// 深色卡面的遮罩不透明度**建议下限**（二十九期 F6）：保证白字可读。
const int darkFaceMinMaskOpacity = 55;

/// 浅色卡面的遮罩不透明度**建议下限**（二十九期 F6）：保证深字可读。
const int lightFaceMinMaskOpacity = 72;

/// 按卡面平均亮度给出遮罩不透明度的建议值（0–100）。
///
/// [luminance] 为 null（未计算/无卡面）按深色处理。仅作建议，不强制覆盖用户选择。
int suggestedFaceMaskOpacity(double? luminance) =>
    (luminance == null || luminance < darkFaceLuminanceThreshold)
        ? darkFaceMinMaskOpacity
        : lightFaceMinMaskOpacity;

/// 生成卡面可读性遮罩渐变（二十九期 F6）。
///
/// [opacity] 为 0–100：0 = 不叠遮罩、100 = 最浓；[isDark] 决定遮罩颜色
/// （深色图用黑遮罩配白字、浅色图用白遮罩配深字）。
LinearGradient faceMaskGradient({
  required bool isDark,
  required int opacity,
}) {
  final base = opacity.clamp(0, 100) / 100.0;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: isDark
        ? [
            Colors.black.withValues(alpha: base),
            Colors.black.withValues(alpha: base * 0.33),
          ]
        : [
            Colors.white.withValues(alpha: base),
            Colors.white.withValues(alpha: base * 0.42),
          ],
  );
}

/// 计算图片平均亮度（0=黑，1=白）。
///
/// 先按 [targetWidth] 降采样解码（防大图内存尖峰），再逐像素取
/// Rec.709 亮度（0.2126R + 0.7152G + 0.0722B）求均值。
Future<double> averageImageLuminance(
  Uint8List bytes, {
  int targetWidth = 24,
}) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: targetWidth);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return 0;
      final px = data.buffer.asUint8List();
      var sum = 0.0;
      var count = 0;
      for (var i = 0; i + 3 < px.length; i += 4) {
        sum += (0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2]) / 255.0;
        count++;
      }
      return count == 0 ? 0 : sum / count;
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// 账户余额卡（二十八期 F2）：**银行卡比例**，账户名 / 余额 / 备注叠在卡面上。
///
/// - 有卡面：图片铺满 + 按图片**平均亮度自适应**的渐变遮罩（深色图 → 白字 +
///   深色遮罩；浅色图 → 深字 + 浅色遮罩），保证文字可读；
/// - 无卡面：沿用既有 `primaryContainer` 默认样式（行为不变）。
class AccountBalanceCard extends StatefulWidget {
  const AccountBalanceCard({super.key, required this.account});

  final AccountBrief account;

  @override
  State<AccountBalanceCard> createState() => _AccountBalanceCardState();
}

class _AccountBalanceCardState extends State<AccountBalanceCard> {
  /// 卡面平均亮度；null = 未计算（或深色默认，保证白字可读）。
  double? _luminance;

  @override
  void initState() {
    super.initState();
    _recompute();
  }

  @override
  void didUpdateWidget(AccountBalanceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.account.cardFace, widget.account.cardFace)) {
      _recompute();
    }
  }

  Future<void> _recompute() async {
    final bytes = widget.account.cardFace;
    if (bytes == null) {
      if (mounted) setState(() => _luminance = null);
      return;
    }
    try {
      final lum = await averageImageLuminance(bytes);
      if (mounted && identical(widget.account.cardFace, bytes)) {
        setState(() => _luminance = lum);
      }
    } catch (_) {
      // 解码失败：保持默认深色遮罩（白字可读），不影响其余信息展示。
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = widget.account;
    final face = a.cardFace;
    final hasFace = face != null;
    final isDark = !hasFace || _luminance == null ||
        _luminance! < darkFaceLuminanceThreshold;
    final onFace = hasFace ? (isDark ? Colors.white : Colors.black87) : null;

    return AspectRatio(
      aspectRatio: accountCardAspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasFace)
              Image.memory(
                face,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: scheme.primaryContainer),
              )
            else
              ColoredBox(color: scheme.primaryContainer),
            if (hasFace)
              DecoratedBox(
                decoration: BoxDecoration(
                  // 二十九期 F6：用户设定值优先；未设置时按亮度自动建议。
                  gradient: faceMaskGradient(
                    isDark: isDark,
                    opacity:
                        a.cardFaceOpacity ??
                        suggestedFaceMaskOpacity(_luminance),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 二十九期 F3 / D3：卡面不再显示账户名（仅余额 + 备注）。
                  const Spacer(),
                  Text(
                    (a.balance < 0 ? '-' : '') + formatFen(a.balance.abs()),
                    style: TextStyle(
                      fontSize: AppTokens.fontBalanceHero,
                      fontWeight: FontWeight.bold,
                      color: !hasFace
                          ? (a.balance < 0 ? Colors.red : Colors.black87)
                          : (a.balance < 0
                              ? (isDark
                                  ? const Color(0xFFFF9E9E)
                                  : Colors.red)
                              : onFace),
                    ),
                  ),
                  if (a.note != null && a.note!.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      a.note!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: hasFace
                            ? onFace!.withValues(alpha: 0.85)
                            : Colors.black54,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
