import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/app_toast.dart';
import 'account_balance_card.dart' show cardFaceAspectRatio;

/// 裁剪输出上限高度（卡面 680 高，宽度 = 680 × [cardFaceAspectRatio] = 1088）。
const int cardFaceOutputHeight = 680;

/// 「列表行背景横条」裁剪比例（二十九期 F8/D12=A：约 4:1）。
const double cardFaceStripAspectRatio = 4.0;

/// 「列表行背景横条」裁剪输出高度（4:1 → 宽 800）。
const int cardFaceStripOutputHeight = 200;

/// 裁剪页解码时限制的最大宽度（大图先降采样再解码，防内存尖峰）。
const int cardFaceDecodeWidthCap = 1440;

/// 取景框高对比描边色（三十期 F5 / I10）：外圈深色拉边 + 内侧白色细线，
/// 保证**纯白卡面**贴在浅色 App 背景上时边界依然清晰可辨。
const Color _frameOuterColor = Color(0xFF1B1F27);
const Color _frameInnerColor = Color(0xFFFFFFFF);

/// 取景框描边（外 2px 深色 + 内 1px 浅色），不拦截手势。
class _FrameBorder extends StatelessWidget {
  const _FrameBorder();

  static const double _radius = 12;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(color: _frameOuterColor, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_radius - 2),
            border: Border.all(color: _frameInnerColor, width: 1),
          ),
        ),
      ),
    );
  }
}

/// 把 [source] 中「取景框可见区域」裁成 [outHeight] 高、卡面统一比例的 PNG 字节。
///
/// 坐标换算：取景框（viewport）坐标 `[0,0,frameSize]` 经 [transform] 的**逆矩阵**
/// 映射回图片像素坐标，得到源矩形 `srcRect`；因 [transform] 仅含等比缩放 + 平移，
/// `srcRect` 与取景框保持同一比例（不拉伸、无变形）。再 `drawImageRect` 到固定
/// 输出尺寸，**只取框内像素**（框外不参与）。
Future<Uint8List> cropViewportToPng({
  required ui.Image source,
  required Size frameSize,
  required Matrix4 transform,
  int outHeight = cardFaceOutputHeight,
  double aspectRatio = cardFaceAspectRatio,
}) async {
  final inverse = Matrix4.inverted(transform);
  final topLeft = MatrixUtils.transformPoint(inverse, Offset.zero);
  final bottomRight = MatrixUtils.transformPoint(
    inverse,
    Offset(frameSize.width, frameSize.height),
  );
  final imageRect = Rect.fromLTWH(
    0,
    0,
    source.width.toDouble(),
    source.height.toDouble(),
  );
  final srcRect = _clampPreserveAspect(
    Rect.fromPoints(topLeft, bottomRight),
    imageRect,
    aspectRatio,
  );

  final outWidth = (outHeight * aspectRatio).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    source,
    srcRect,
    Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(outWidth, outHeight);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('裁剪编码失败');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// 把 [r] 限制在 [bounds] 内，且保持 [aspectRatio]（避免边缘出现透明/黑边、拉伸）。
Rect _clampPreserveAspect(Rect r, Rect bounds, double aspectRatio) {
  var w = r.width;
  var h = r.height;
  if (w / h > aspectRatio) {
    w = h * aspectRatio;
  } else {
    h = w / aspectRatio;
  }
  if (w > bounds.width) {
    w = bounds.width;
    h = w / aspectRatio;
  }
  if (h > bounds.height) {
    h = bounds.height;
    w = h * aspectRatio;
  }
  final center = r.center;
  var left = center.dx - w / 2;
  var top = center.dy - h / 2;
  left = left.clamp(bounds.left, bounds.right - w).toDouble();
  top = top.clamp(bounds.top, bounds.bottom - h).toDouble();
  return Rect.fromLTWH(left, top, w, h);
}

/// 卡面裁剪页（二十八期 F2）：固定**卡面统一比例**取景框 + 图片**拖动 / 双指缩放**
/// （本期不做旋转/翻转，D10=A），确认后返回**框内像素**的 PNG 字节；取消返回 null。
class CardFaceCropScreen extends StatefulWidget {
  const CardFaceCropScreen({
    super.key,
    required this.sourceBytes,
    this.aspectRatio = cardFaceAspectRatio,
    this.outputHeight = cardFaceOutputHeight,
    this.frameHint = '拖动 / 双指缩放，把要用的部分放进卡面比例取景框',
    @visibleForTesting this.cropOverride,
    @visibleForTesting this.decodedOverride,
  });

  final Uint8List sourceBytes;

  /// 取景框/输出比例（默认统一卡面比例；列表行横条传 4:1）。
  final double aspectRatio;

  /// 裁剪输出高度（默认卡面 680；横条 200）。
  final int outputHeight;

  /// 取景框说明文案。
  final String frameHint;

  /// 测试注入：替换真实裁剪实现（真实实现见 [cropViewportToPng]）。
  final Future<Uint8List> Function(
    ui.Image source,
    Size frameSize,
    Matrix4 transform,
  )? cropOverride;

  /// 测试注入：跳过解码直接使用已解码图片。
  final ui.Image? decodedOverride;

  @override
  State<CardFaceCropScreen> createState() => _CardFaceCropScreenState();
}

class _CardFaceCropScreenState extends State<CardFaceCropScreen> {
  final TransformationController _tc = TransformationController();
  ui.Image? _image;
  Size _frameSize = Size.zero;
  bool _ready = false;
  bool _initialized = false;
  bool _busy = false;
  bool _ownsImage = true;

  @override
  void initState() {
    super.initState();
    final injected = widget.decodedOverride;
    if (injected != null) {
      _image = injected;
      _ownsImage = false;
      _ready = true;
    } else {
      _decode();
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    if (_ownsImage) _image?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(
        widget.sourceBytes,
        targetWidth: cardFaceDecodeWidthCap,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _image = frame.image;
        _ready = true;
      });
    } catch (e) {
      if (mounted) {
        showAppToast(context, '图片无法读取：$e');
        Navigator.of(context).pop();
      }
    }
  }

  Widget _buildViewport() {
    final image = _image!;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 自适应：取景框既不超出可用横向，也不超出可用纵向（小屏不溢出）。
        var frameW = constraints.maxWidth;
        var frameH = frameW / widget.aspectRatio;
        if (frameH > constraints.maxHeight) {
          frameH = constraints.maxHeight;
          frameW = frameH * widget.aspectRatio;
        }
        _frameSize = Size(frameW, frameH);
        final coverScale = math.max(
          frameW / image.width,
          frameH / image.height,
        );
        if (!_initialized) {
          // 初始：等比缩放到「铺满取景框」并居中（post-frame 设置，避免 build 期通知）。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _initialized) return;
            final tx = frameW / 2 - coverScale * image.width / 2;
            final ty = frameH / 2 - coverScale * image.height / 2;
            _tc.value = Matrix4.identity()
              ..translateByDouble(tx, ty, 0, 1)
              ..scaleByDouble(coverScale, coverScale, 1, 1);
            setState(() => _initialized = true);
          });
        }
        return Center(
          child: SizedBox(
            width: frameW,
            height: frameH,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: InteractiveViewer(
                      transformationController: _tc,
                      constrained: false,
                      minScale: _initialized ? coverScale : 0.01,
                      maxScale: coverScale * 8,
                      boundaryMargin: EdgeInsets.zero,
                      clipBehavior: Clip.hardEdge,
                      child: RawImage(
                        image: image,
                        width: image.width.toDouble(),
                        height: image.height.toDouble(),
                      ),
                    ),
                  ),
                ),
                // 三十期 F5 / I10：高对比描边（不拦截拖动 / 缩放手势）。
                const Positioned.fill(
                  child: IgnorePointer(child: _FrameBorder()),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirm() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    try {
      final override = widget.cropOverride;
      final bytes = override != null
          ? await override(_image!, _frameSize, _tc.value)
          : await cropViewportToPng(
              source: _image!,
              frameSize: _frameSize,
              transform: _tc.value,
              outHeight: widget.outputHeight,
              aspectRatio: widget.aspectRatio,
            );
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (e) {
      if (mounted) showAppToast(context, '裁剪失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: '裁剪卡面',
      // 三十期 F5 / I12：页面不再滚动（取景区与底部按钮固定），
      // 彻底解决「拖图时把页面滚走」的手势抢用。
      scrollable: false,
      bottom: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: (_ready && !_busy) ? _confirm : null,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('确认'),
            ),
          ),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 12),
          child: Text(
            widget.frameHint,
            style: const TextStyle(color: AppTokens.textTertiary, fontSize: 12),
          ),
        ),
        Expanded(
          child: _ready
              ? _buildViewport()
              : AspectRatio(
                  aspectRatio: widget.aspectRatio,
                  child: const Center(child: CircularProgressIndicator()),
                ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
