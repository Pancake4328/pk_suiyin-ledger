import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'card_face_encoder.dart';

import '../../shared/app_theme.dart';
import '../../shared/ui/account_face_strip.dart' show lightFaceAdvice;
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/app_toast.dart';
import 'account_balance_card.dart'
    show
        averageImageLuminance,
        cardFaceAspectRatio,
        darkFaceLuminanceThreshold,
        faceMaskGradient,
        suggestedFaceMaskOpacity;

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

/// 取景框描边 Key（供测试断言高对比描边确实渲染）。
const Key cropFrameBorderKey = Key('p30-crop-frame-border');

/// 取景框描边（外 2px 深色 + 内 1px 浅色），不拦截手势。
class _FrameBorder extends StatelessWidget {
  const _FrameBorder({super.key});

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

/// 一体化裁剪结果（三十期 F5）：**卡面 + 列表行横条 + 遮罩不透明度** 一次回传。
///
/// 两步都完成才会构造该对象；调用方据此一次性写入待保存状态（中途取消返回 null）。
class CardFaceCropResult {
  const CardFaceCropResult({
    required this.cardFace,
    required this.cardFaceStrip,
    required this.cardFaceOpacity,
  });

  /// 第 1 步裁出的卡面 PNG。
  final Uint8List cardFace;

  /// 第 2 步裁出的 4:1 列表行横条 PNG。
  final Uint8List cardFaceStrip;

  /// 页内设定的遮罩不透明度（0–100）。
  final int cardFaceOpacity;
}

/// 把 [source] 中「取景框可见区域」裁成 [outHeight] 高、[aspectRatio] 比例的 **JPEG 字节**。
///
/// 三十四期 F3（技术债 2）：编码由 PNG 改为 JPEG（quality 80）——同一张卡面从
/// 0.8~2 MB 降到百 KB 级；`dart:ui` 无 JPEG 编码器，故用纯 Dart 的 `package:image`
/// （Web/Android 行为一致，不引入平台通道）。输出尺寸与比例**不变**，观感不变。
///
/// 坐标换算：取景框（viewport）坐标 `[0,0,frameSize]` 经 [transform] 的**逆矩阵**
/// 映射回图片像素坐标，得到源矩形 `srcRect`；因 [transform] 仅含等比缩放 + 平移，
/// `srcRect` 与取景框保持同一比例（不拉伸、无变形）。再 `drawImageRect` 到固定
/// 输出尺寸，**只取框内像素**（框外不参与）。
Future<Uint8List> cropViewportToJpeg({
  required ui.Image source,
  required Size frameSize,
  required Matrix4 transform,
  int outHeight = cardFaceOutputHeight,
  double aspectRatio = cardFaceAspectRatio,
  int quality = 80,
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
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw StateError('裁剪编码失败');
      final raster = img.Image.fromBytes(
        width: outWidth,
        height: outHeight,
        bytes: data.buffer,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );
      return encodeCardFaceJpeg(raster, quality: quality);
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

/// **一体化卡面裁剪页（三十期 F5 / I9 + I10 + I12）**。
///
/// 一个页面内两段式完成：
/// 1. 第 1 步裁**卡面**（[cardFaceAspectRatio]），并**页内设定遮罩不透明度**
///    （含按卡面亮度给出的建议值与实时预览）；
/// 2. 第 2 步裁 **4:1 列表行横条**（[cardFaceStripAspectRatio]）；
///
/// 顶部显示进度并可**返回上一步**；两张都完成才回传 [CardFaceCropResult]，
/// 取消返回 null（不写库、不产生半成品）。页面不滚动，单指拖动只移动图片。
class CardFaceCropScreen extends StatefulWidget {
  const CardFaceCropScreen({
    super.key,
    required this.sourceBytes,
    @visibleForTesting this.cropOverride,
    @visibleForTesting this.decodedOverride,
  });

  final Uint8List sourceBytes;

  /// 测试注入：替换真实裁剪实现（真实实现见 [cropViewportToJpeg]）。
  /// 两步都会调用，可按 `frameSize` 宽高比区分。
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
  final TransformationController _faceTc = TransformationController();
  final TransformationController _stripTc = TransformationController();

  ui.Image? _image;
  bool _ready = false;
  bool _busy = false;
  bool _ownsImage = true;

  /// 0 = 裁卡面；1 = 裁横条。
  int _step = 0;

  Size _faceFrameSize = Size.zero;
  Size _stripFrameSize = Size.zero;
  bool _faceInited = false;
  bool _stripInited = false;

  /// 第 1 步确认后暂存的卡面字节（第 2 步完成时一并回传）。
  Uint8List? _faceBytes;

  /// 用户设定的遮罩不透明度（0–100）；null = 未手动设定（显示亮度建议值）。
  int? _maskOpacity;

  /// 卡面平均亮度（用于遮罩建议与实时预览的颜色分支）；null = 未计算。
  double? _faceLuminance;

  @override
  void initState() {
    super.initState();
    final injected = widget.decodedOverride;
    if (injected != null) {
      _image = injected;
      _ownsImage = false;
      _ready = true;
      _recomputeLuminance();
    } else {
      _decode();
    }
  }

  @override
  void dispose() {
    _faceTc.dispose();
    _stripTc.dispose();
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
      _recomputeLuminance();
    } catch (e) {
      if (mounted) {
        // 三十二期 F2：本页底部有固定按钮，提示上抬避免遮挡。
        showAppToast(
          context,
          '图片无法读取：$e',
          bottomInset: AppTokens.formBottomActionBarHeight,
        );
        Navigator.of(context).pop();
      }
    }
  }

  /// 计算卡面亮度（用于遮罩建议值/预览）；失败保持默认（按深色处理）。
  Future<void> _recomputeLuminance() async {
    final bytes = widget.sourceBytes;
    if (bytes.isEmpty) {
      if (mounted) setState(() => _faceLuminance = null);
      return;
    }
    try {
      final lum = await averageImageLuminance(bytes);
      if (mounted) setState(() => _faceLuminance = lum);
    } catch (_) {
      // 解码失败：保持默认（按深色处理）。
    }
  }

  /// 当前遮罩不透明度：用户设定优先，否则按亮度建议。
  int get _effectiveOpacity =>
      _maskOpacity ?? suggestedFaceMaskOpacity(_faceLuminance);

  bool get _faceIsDark =>
      _faceLuminance == null ||
      _faceLuminance! < darkFaceLuminanceThreshold;

  bool get _isFaceStep => _step == 0;

  double get _stepAspectRatio =>
      _isFaceStep ? cardFaceAspectRatio : cardFaceStripAspectRatio;

  TransformationController get _stepTc => _isFaceStep ? _faceTc : _stripTc;

  bool get _stepInited => _isFaceStep ? _faceInited : _stripInited;

  void _setStepInited() {
    if (_isFaceStep) {
      _faceInited = true;
    } else {
      _stripInited = true;
    }
  }

  Widget _buildViewport() {
    final image = _image!;
    final ratio = _stepAspectRatio;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 自适应：取景框既不超出可用横向，也不超出可用纵向（小屏不溢出）。
        var frameW = constraints.maxWidth;
        var frameH = frameW / ratio;
        if (frameH > constraints.maxHeight) {
          frameH = constraints.maxHeight;
          frameW = frameH * ratio;
        }
        final size = Size(frameW, frameH);
        if (_isFaceStep) {
          _faceFrameSize = size;
        } else {
          _stripFrameSize = size;
        }
        final tc = _stepTc;
        final inited = _stepInited;
        final coverScale = math.max(
          frameW / image.width,
          frameH / image.height,
        );
        if (!inited) {
          // 初始：等比缩放到「铺满取景框」并居中（post-frame 设置，避免 build 期通知）。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_isFaceStep ? _faceInited : _stripInited) return;
            final tx = frameW / 2 - coverScale * image.width / 2;
            final ty = frameH / 2 - coverScale * image.height / 2;
            tc.value = Matrix4.identity()
              ..translateByDouble(tx, ty, 0, 1)
              ..scaleByDouble(coverScale, coverScale, 1, 1);
            setState(_setStepInited);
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
                      transformationController: tc,
                      constrained: false,
                      minScale: inited ? coverScale : 0.01,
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
                // 第 1 步：页内遮罩实时预览（与详情页同一 faceMaskGradient）。
                if (_isFaceStep)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: faceMaskGradient(
                              isDark: _faceIsDark,
                              opacity: _effectiveOpacity,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // 三十期 F5 / I10：高对比描边（不拦截拖动 / 缩放手势）。
                const Positioned.fill(
                  child: IgnorePointer(
                    child: _FrameBorder(key: cropFrameBorderKey),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<Uint8List> _cropCurrent({
    required Size frameSize,
    required Matrix4 transform,
    required bool strip,
  }) {
    final override = widget.cropOverride;
    if (override != null) return override(_image!, frameSize, transform);
    return cropViewportToJpeg(
      source: _image!,
      frameSize: frameSize,
      transform: transform,
      outHeight: strip ? cardFaceStripOutputHeight : cardFaceOutputHeight,
      aspectRatio: strip ? cardFaceStripAspectRatio : cardFaceAspectRatio,
    );
  }

  /// 第 1 步 → 第 2 步：先裁出卡面字节。
  Future<void> _next() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _cropCurrent(
        frameSize: _faceFrameSize,
        transform: _faceTc.value,
        strip: false,
      );
      if (!mounted) return;
      setState(() {
        _faceBytes = bytes;
        _step = 1;
      });
    } catch (e) {
      if (mounted) {
        showAppToast(
          context,
          '裁剪失败：$e',
          bottomInset: AppTokens.formBottomActionBarHeight,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _back() {
    if (_busy) return;
    setState(() => _step = 0);
  }

  /// 第 2 步完成：裁出横条并与卡面、遮罩一并回传。
  Future<void> _finish() async {
    final face = _faceBytes;
    if (!_ready || _busy || face == null) return;
    setState(() => _busy = true);
    try {
      final strip = await _cropCurrent(
        frameSize: _stripFrameSize,
        transform: _stripTc.value,
        strip: true,
      );
      if (mounted) {
        Navigator.of(context).pop(
          CardFaceCropResult(
            cardFace: face,
            cardFaceStrip: strip,
            cardFaceOpacity: _effectiveOpacity,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showAppToast(
          context,
          '裁剪失败：$e',
          bottomInset: AppTokens.formBottomActionBarHeight,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '第 ${_step + 1}/2 步 · ${_isFaceStep ? '裁剪卡面' : '裁剪横条 4:1'}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _isFaceStep
                ? '拖动 / 双指缩放，把要用的部分放进卡面取景框'
                : '再裁一条 4:1 横条，用作「选择账户」列表行的背景',
            style: const TextStyle(
              color: AppTokens.textTertiary,
              fontSize: 12,
            ),
          ),
          // 三十二期 F4 / D7=A：设置卡面时提示优先使用浅色图片。
          if (_isFaceStep) ...[
            const SizedBox(height: 2),
            const Text(
              lightFaceAdvice,
              style: TextStyle(
                color: AppTokens.textTertiary,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 第 1 步的遮罩不透明度调节（含建议值与实时预览）。
  Widget _buildOpacityControls() {
    final opacity = _effectiveOpacity;
    final suggested = suggestedFaceMaskOpacity(_faceLuminance);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.opacity,
                size: 18,
                color: AppTokens.textSecondary,
              ),
              Expanded(
                child: Slider(
                  value: opacity.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _maskOpacity = v.round()),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '$opacity%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (_faceLuminance != null && opacity < suggested)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Text(
                '建议不低于 $suggested%（保证卡面文字可读）',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBottom() {
    final spinner = const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    if (_isFaceStep) {
      return Row(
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
              onPressed: (_ready && !_busy) ? _next : null,
              child: _busy ? spinner : const Text('下一步'),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _busy ? null : _back,
            child: const Text('上一步'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            onPressed: (_ready && !_busy) ? _finish : null,
            child: _busy ? spinner : const Text('完成'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: '裁剪卡面',
      // 三十期 F5 / I12：页面不再滚动（取景区与底部按钮固定），
      // 彻底解决「拖图时把页面滚走」的手势抢用。
      scrollable: false,
      bottom: _buildBottom(),
      children: [
        _buildHeader(),
        Expanded(
          child: _ready
              ? _buildViewport()
              : AspectRatio(
                  aspectRatio: _stepAspectRatio,
                  child: const Center(child: CircularProgressIndicator()),
                ),
        ),
        if (_ready && _isFaceStep) _buildOpacityControls(),
        const SizedBox(height: 8),
      ],
    );
  }
}
