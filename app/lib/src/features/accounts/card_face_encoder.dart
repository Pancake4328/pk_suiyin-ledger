import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 卡面 JPEG 编码参数（三十四期 F3）。
const int cardFaceJpegQuality = 80;

/// 单张卡面/横条的目标体积上限（字节）。
const int cardFaceTargetMaxBytes = 250 * 1024;

/// 体积超限时的逐级缩小比例（仅在需要时启用，正常照片第一档即可通过）。
const List<double> _fallbackScales = <double>[1.0, 0.8, 0.6, 0.45, 0.32];

/// 把光栅图编码为 JPEG，并**保证体积尽量落在 [cardFaceTargetMaxBytes] 以内**。
///
/// 为什么需要分级：纯噪声这类高频图在质量 80 下几乎不可压（1 MP ≈ 1 MB），
/// 因此超限时按 [_fallbackScales] 等比缩小后再压；取第一个达标的档位，
/// 全都不达标则返回其中体积最小的结果（保证不比原图更大由调用方判断）。
Uint8List encodeCardFaceJpeg(
  img.Image raster, {
  int quality = cardFaceJpegQuality,
  int maxBytes = cardFaceTargetMaxBytes,
}) {
  Uint8List? best;
  for (final scale in _fallbackScales) {
    final candidate = scale >= 1.0
        ? raster
        : img.copyResize(
            raster,
            width: (raster.width * scale).round().clamp(1, raster.width),
            interpolation: img.Interpolation.average,
          );
    final out = Uint8List.fromList(img.encodeJpg(candidate, quality: quality));
    if (out.length <= maxBytes) return out;
    if (best == null || out.length < best.length) best = out;
  }
  return best!;
}
