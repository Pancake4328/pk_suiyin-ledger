import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'label_slot_layout.dart';

/// 基准字号。
const double _baseFontSize = 9;

/// 字号下限（极端情况下的最后一道保险）。
const double _minFontSize = 7;

/// 实测单行标签行高（含 2px 安全余量）：用当前设备字体度量，避免不同设备行高差异导致压叠。
double _measuredLineHeight(
    [String? fontFamily, List<String>? fontFamilyFallback]) {
  final tp = TextPainter(
    text: TextSpan(
        text: '国',
        style: TextStyle(
            fontSize: _baseFontSize,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final h = tp.height;
  tp.dispose();
  return h + 2;
}

/// 单条饼图弧（纯数据，便于单测；占比最大扇区从 9 点方向开始顺时针铺开）。
typedef PieArc = ({
  double start,
  double sweep,
  double ratio,
  Color color,
  String text,

  /// 是否绘制文字标签：占比 >= [labelThreshold] 才绘制（默认 0，即全部绘制）。
  bool showLabel,
});

/// 截短分类名（超过 6 字加省略号）。
String shortPieLabel(String name) =>
    name.length > 6 ? '${name.substring(0, 6)}…' : name;

/// 由原始分类数据构建饼图弧序列：
/// - 过滤金额为 0 或非有限值的分类
/// - 占比按**有效金额绝对值之和**归一
/// - 占比 >= [labelThreshold] 的弧 `showLabel = true`（默认 0，即全部绘制文字标签）
List<PieArc> buildPieArcs(
  List<({String name, double value, Color color})> data, {
  double labelThreshold = 0,
}) {
  final items = data.where((d) => d.value != 0 && d.value.isFinite).toList();
  final total = items.fold<double>(0, (s, d) => s + d.value.abs());
  if (total <= 0) return const <PieArc>[];
  final ratios = [for (final d in items) d.value.abs() / total];
  var maxIndex = 0;
  for (var i = 1; i < ratios.length; i++) {
    if (ratios[i] > ratios[maxIndex]) maxIndex = i;
  }
  final starts = pieArcStarts(ratios: ratios, maxIndex: maxIndex);
  return <PieArc>[
    for (var i = 0; i < ratios.length; i++)
      (
        start: starts[i],
        sweep: ratios[i] * math.pi * 2,
        ratio: ratios[i],
        color: items[i].color,
        text:
            '${shortPieLabel(items[i].name)} ${(ratios[i] * 100).toStringAsFixed(1)}%',
        showLabel: ratios[i] >= labelThreshold,
      ),
  ];
}

/// 环形（甜甜圈）几何指标（十七期 F1）：内径占外径 [innerRatio]（默认 0.55）。
///
/// - [innerRadius] = 外径 × [innerRatio]
/// - [ringWidth] = 外径 × (1 - [innerRatio])
/// - [midRadius] = 环带中线半径（描边圆弧的半径）
({double innerRadius, double ringWidth, double midRadius}) pieRingMetrics(
  double outerRadius, {
  double innerRatio = 0.55,
}) {
  final innerRadius = outerRadius * innerRatio;
  final ringWidth = outerRadius - innerRadius;
  return (
    innerRadius: innerRadius,
    ringWidth: ringWidth,
    midRadius: outerRadius - ringWidth / 2,
  );
}

/// 饼边缘 → 标签锚点列的水平间距。
const double _colGap = 22;

/// 扇区中点是否位于右半侧。
bool _isRightSide(double mid) => math.cos(mid) >= 0;

TextPainter _layoutLabelText(String text, double fontSize, Color color,
        [String? fontFamily, List<String>? fontFamilyFallback]) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
            fontSize: fontSize,
            color: color,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

/// 字号自适应 + 标签列宽（第一遍测量与画笔共用，保证两遍一致）。
({double fontSize, List<TextPainter> painters, double colW}) _fitPieLabels({
  required List<PieArc> arcs,
  required double width,
  required double span,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  var fontSize = _baseFontSize;
  late List<TextPainter> painters;
  var colW = 0.0;
  while (true) {
    painters = [
      for (final a in arcs)
        _layoutLabelText(
            a.text, fontSize, a.color, fontFamily, fontFamilyFallback)
    ];
    colW = 0;
    for (var i = 0; i < arcs.length; i++) {
      if (!arcs[i].showLabel) continue;
      colW = math.max(colW, painters[i].width);
    }
    colW = math.min(colW, math.max(12.0, width / 2 - 30));

    var ok = true;
    for (final side in const [true, false]) {
      final idxs = <int>[
        for (var i = 0; i < arcs.length; i++)
          if (arcs[i].showLabel &&
              _isRightSide(arcs[i].start + arcs[i].sweep / 2) == side)
            i
      ];
      if (idxs.length <= 1) continue;
      var h = 0.0;
      for (final i in idxs) {
        h = math.max(h, painters[i].height);
      }
      if ((idxs.length - 1) * (h + 4) > span) {
        ok = false;
        break;
      }
    }
    if (ok || fontSize <= _minFontSize) break;
    fontSize -= 0.5;
  }
  return (fontSize: fontSize, painters: painters, colW: colW);
}

/// 第一遍：按槽位算法求出左右标签**相对圆心**的纵向实际占用（不含半径/边距）。
///
/// 左右两组各自撑开后再取并集，因此「标签集中在下半部」会得到
/// `usedTop ≈ 0`、`usedBottom` 很大，图表上下留白据此非对称分配。
({double usedTop, double usedBottom}) _measureLabelSpan({
  required List<PieArc> arcs,
  required double radius,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final measured = _measuredLineHeight(fontFamily, fontFamilyFallback);
  var usedTop = 0.0;
  var usedBottom = 0.0;
  for (final side in const [true, false]) {
    final idxs = <int>[
      for (var i = 0; i < arcs.length; i++)
        if (arcs[i].showLabel &&
            _isRightSide(arcs[i].start + arcs[i].sweep / 2) == side)
          i
    ];
    if (idxs.isEmpty) continue;
    final naturalY = <double>[
      for (final i in idxs)
        math.sin(arcs[i].start + arcs[i].sweep / 2) * (radius + _colGap)
    ];
    final span = labelVerticalSpan(
      naturalY: naturalY,
      heights: [for (final _ in idxs) measured],
    );
    usedTop = math.max(usedTop, span.usedTop);
    usedBottom = math.max(usedBottom, span.usedBottom);
  }
  return (usedTop: usedTop, usedBottom: usedBottom);
}

/// 普通饼图 + 环绕标签 + 两段折线引导线（自绘 v11）：
/// - **扇区白缝**：相邻扇区之间用白色细线分隔
/// - 起始角：**最大扇区从 12 点开始**顺时针展开
/// - 标签：按扇区**垂直位置**排序（[layoutSideSlots]）→ 保序 + 行高自适应间距 + 上下留白随标签分布非对称（动态图高）
/// - **标签文字与引线颜色跟随扇区颜色**
/// - 引导线：**水平段（贴标签）+ 斜线段（连到扇区外沿）**
/// - 占比 >= [labelThreshold] 的扇区绘制文字标签（默认 0，即全部绘制）；金额为 0 的扇区不画不标
class LabeledPieChart extends StatelessWidget {
  const LabeledPieChart({
    super.key,
    required this.data,
    this.height = 220,
    this.labelThreshold = 0,
    this.fontFamily,
    this.fontFamilyFallback,
  });

  final List<({String name, double value, Color color})> data;

  /// 基准图高（标签多时会自动加高）。
  final double height;

  /// 低于该占比的扇区不标注（默认 0 = 全部标注）。
  final double labelThreshold;

  /// 标签字体族（为空则用平台默认；建议传主题字体，保证中文标签可读）。
  final String? fontFamily;

  /// 标签字体回退链（例如 CJK 字体 + 拉丁字体，保证「中文 + 金额」都能显示）。
  final List<String>? fontFamilyFallback;

  ({int left, int right}) _sideCounts() {
    final arcs = buildPieArcs(data, labelThreshold: labelThreshold);
    var left = 0;
    var right = 0;
    for (final a in arcs) {
      if (!a.showLabel) continue;
      final mid = a.start + a.sweep / 2;
      if (math.cos(mid) >= 0) {
        right++;
      } else {
        left++;
      }
    }
    return (left: left, right: right);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.hasBoundedWidth ? constraints.maxWidth : height;
        const margin = 8.0;
        final measured =
            _measuredLineHeight(fontFamily, fontFamilyFallback);
        final counts = _sideCounts();
        // 第一遍：仅用于字号/半径基线与槽位测量。
        final h1 = pieChartHeightFor(
          maxSideLabels: math.max(counts.left, counts.right),
          baseHeight: height,
          // 行高按**当前设备字体实测**（不再是常量 16），否则在行高偏大的设备上
          // 图高不足 → 标签压叠。
          lineHeight: measured,
        );

        var chartHeight = h1;
        var cy = h1 / 2;
        var radius = math.max(12.0, h1 / 2 - margin);
        var fontSize = _baseFontSize;
        final arcs = buildPieArcs(data, labelThreshold: labelThreshold);
        if (arcs.isNotEmpty && counts.left + counts.right > 0) {
          final fit1 = _fitPieLabels(
              arcs: arcs,
              width: width,
              span: h1 - 2 * margin,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFamilyFallback);
          fontSize = fit1.fontSize;
          radius = math.max(
            12.0,
            math.min(width / 2 - fit1.colW - _colGap - 8, h1 / 2 - margin),
          );
          // 标签相对圆心的真实纵向占用（不含半径）。
          final used = _measureLabelSpan(
              arcs: arcs,
              radius: radius,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFamilyFallback);
          // 上/下所需 = 圆环本体（半径）与标签实际占用中的较大者：
          // 圆环始终放得下（半径保护），标签则严格按分布留白。
          final requiredTop = math.max(radius, used.usedTop);
          final requiredBottom = math.max(radius, used.usedBottom);
          final minHeight = 2 * radius + 2 * margin;
          chartHeight = asymmetricChartHeight(
            usedTop: requiredTop,
            usedBottom: requiredBottom,
            minHeight: minHeight,
            margin: margin,
          );
          cy = asymmetricChartCenterY(usedTop: requiredTop, margin: margin);
        }

        return SizedBox(
          width: double.infinity,
          height: chartHeight,
          child: CustomPaint(
            painter: _PiePainter(
              data,
              labelThreshold,
              cy: cy,
              margin: margin,
              radius: radius,
              fontSize: fontSize,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFamilyFallback,
            ),
          ),
        );
      },
    );
  }
}

/// 单个标签的信息。
class _Label {
  _Label({
    required this.right,
    required this.y,
    required this.edge,
    required this.colX,
    required this.painter,
    required this.color,
  });

  final bool right;
  double y;

  /// 扇区外沿的连接点（斜线段终点）。
  final Offset edge;

  /// 标签锚点列 x。
  final double colX;

  final TextPainter painter;
  final Color color;
}

class _PiePainter extends CustomPainter {
  _PiePainter(
    this.data,
    this.labelThreshold, {
    required this.cy,
    this.margin = 8,
    required this.radius,
    required this.fontSize,
    this.fontFamily,
    this.fontFamilyFallback,
  });

  final List<({String name, double value, Color color})> data;
  final double labelThreshold;

  /// 圆心 y（按标签分布非对称计算，**不再固定为 size.height / 2**）。
  final double cy;

  /// 上下边距。
  final double margin;

  /// 外径（由第一遍按「宽度约束 ∩ 半径保护」算定，两遍一致，避免环被压小或放大）。
  final double radius;

  /// 第一遍自适应的字号（两遍一致）。
  final double fontSize;

  /// 标签字体（四十期 F3：继承应用字体，保证中文标签在任意字体环境下可读）。
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  void paint(Canvas canvas, Size size) {
    final arcs = buildPieArcs(data, labelThreshold: labelThreshold);
    if (arcs.isEmpty) return;
    final cx = size.width / 2;

    final top = margin;
    final bottom = math.max(top, size.height - margin);

    // ② 字号：直接复用第一遍结果（保证测量与绘制一致）
    final painters = <TextPainter>[
      for (final a in arcs)
        _layoutLabelText(
            a.text, fontSize, a.color, fontFamily, fontFamilyFallback)
    ];

    // ④ 画环 + 白缝分隔线（内径 = 外径 × 0.55，中心自然留空）
    final ring = pieRingMetrics(radius);
    final ringRect =
        Rect.fromCircle(center: Offset(cx, cy), radius: ring.midRadius);
    for (final a in arcs) {
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ring.ringWidth
        ..strokeCap = StrokeCap.butt
        ..color = a.color;
      canvas.drawArc(ringRect, a.start, a.sweep, false, arcPaint);
    }
    final sepPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = arcs.length > 12 ? 1.0 : 1.5;
    for (final a in arcs) {
      if (a.sweep < 0.004) continue; // 极小扇区不分割，避免整片被白线吃掉
      final ang = a.start;
      // 白缝只画在环带内（内径 → 外径），保持缝隙宽度与观感不变
      final inner = ring.innerRadius;
      canvas.drawLine(
        Offset(cx + math.cos(ang) * inner, cy + math.sin(ang) * inner),
        Offset(
            cx + math.cos(ang) * (radius + 1), cy + math.sin(ang) * (radius + 1)),
        sepPaint,
      );
    }

    // ⑤ 标签锚点（仅参与文字标注的弧）
    final labels = <_Label>[];
    for (var i = 0; i < arcs.length; i++) {
      final a = arcs[i];
      if (!a.showLabel) continue;
      final mid = a.start + a.sweep / 2;
      final dirX = math.cos(mid);
      final dirY = math.sin(mid);
      final right = dirX >= 0;
      labels.add(_Label(
        right: right,
        y: cy + dirY * (radius + _colGap),
        // 引线起点外移 6px：与扇区之间留出**可见间距**，视觉上不再"压在扇区上"
        edge: Offset(cx + dirX * (radius + 6), cy + dirY * (radius + 6)),
        colX: right ? cx + radius + _colGap : cx - radius - _colGap,
        painter: painters[i],
        color: a.color,
      ));
    }

    // ⑥ 槽位布局：按扇区**垂直位置**排序 → 保序 + 行高自适应（**不整组居中**，
    // 保留真实纵向分布，使上下留白与第一遍一致）。
    // 行高统一按**实测行高**传入，保证在行高偏大的设备上间距足够（不压叠）。
    final measured = _measuredLineHeight();
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList();
      if (list.isEmpty) continue;
      final ys = layoutSideSlots(
        naturalY: [for (final l in list) l.y],
        heights: [for (final _ in list) measured],
        top: top,
        bottom: bottom,
        center: false,
      );
      for (var i = 0; i < list.length; i++) {
        list[i].y = ys[i];
      }
    }

    // ⑦ 引导线：径向段 → 水平段 → 标签带内短斜段（**全程在饼图外**，绝不压在扇区上）
    final linePaint = Paint()
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    for (final l in labels) {
      linePaint.color = l.color.withValues(alpha: 0.9);
      final poly = Path();
      final pts = leaderPathSmart(
        center: Offset(cx, cy),
        radius: radius,
        rim: l.edge,
        anchor: Offset(l.right ? l.colX + 6 : l.colX - 6, l.y),
        right: l.right,
        clearance: 10,
      );
      poly.moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        poly.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(poly, linePaint);

      final tx = l.right ? l.colX + 6 : l.colX - 6 - l.painter.width;
      final ty = (l.y - l.painter.height / 2)
          .clamp(1.0, math.max(1.0, size.height - l.painter.height - 1.0))
          .toDouble();
      final safeTx = tx
          .clamp(2.0, math.max(2.0, size.width - l.painter.width - 2.0))
          .toDouble();
      l.painter.paint(canvas, Offset(safeTx, ty));
    }

    // ⑧ 极小扇区（showLabel = false）：不画文字，但**照常绘制引线与端点圆点**，保留视觉指向
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < arcs.length; i++) {
      final a = arcs[i];
      if (a.showLabel || a.ratio < labelThreshold) continue;
      final mid = a.start + a.sweep / 2;
      final dirX = math.cos(mid);
      final dirY = math.sin(mid);
      final right = dirX >= 0;
      final edge = Offset(cx + dirX * (radius + 6), cy + dirY * (radius + 6));
      final colX = right ? cx + radius + _colGap : cx - radius - _colGap;
      linePaint.color = a.color.withValues(alpha: 0.9);
      final poly = Path();
      final pts = leaderPathSmart(
        center: Offset(cx, cy),
        radius: radius,
        rim: edge,
        anchor: Offset(right ? colX + 6 : colX - 6, cy + dirY * (radius + _colGap)),
        right: right,
        clearance: 10,
      );
      poly.moveTo(pts.first.dx, pts.first.dy);
      for (var k = 1; k < pts.length; k++) {
        poly.lineTo(pts[k].dx, pts[k].dy);
      }
      canvas.drawPath(poly, linePaint);
      dotPaint.color = a.color;
      canvas.drawCircle(edge, 2.0, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data ||
      oldDelegate.labelThreshold != labelThreshold ||
      oldDelegate.cy != cy ||
      oldDelegate.margin != margin ||
      oldDelegate.radius != radius ||
      oldDelegate.fontSize != fontSize;
}
