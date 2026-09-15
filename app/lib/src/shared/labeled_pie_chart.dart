import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'label_slot_layout.dart';

/// 基准字号。
const double _baseFontSize = 9;

/// 字号下限（极端情况下的最后一道保险）。
const double _minFontSize = 7;

/// 极小扇区阈值：占比低于 1% 的分类**不绘制文字标签**（只保留引线与端点圆点），
/// 避免极小扇区文字互相压叠，同时保留视觉指向。
const double kMinLabelRatio = 0.01;

/// 实测单行标签行高（含 2px 安全余量）：用当前设备字体度量，避免不同设备行高差异导致压叠。
double _measuredLineHeight() {
  final tp = TextPainter(
    text: const TextSpan(text: '国', style: TextStyle(fontSize: _baseFontSize)),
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

  /// 是否绘制文字标签：占比 >= 1%（且 >= [labelThreshold]）才绘制。
  bool showLabel,
});

/// 截短分类名（超过 6 字加省略号）。
String shortPieLabel(String name) =>
    name.length > 6 ? '${name.substring(0, 6)}…' : name;

/// 由原始分类数据构建饼图弧序列：
/// - 过滤金额为 0 或非有限值的分类
/// - 占比按**有效金额绝对值之和**归一
/// - 占比 < 1%（[kMinLabelRatio]）或 < [labelThreshold] 的弧 `showLabel = false`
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
        showLabel: ratios[i] >= labelThreshold && ratios[i] >= kMinLabelRatio,
      ),
  ];
}

/// 中心实心圆颜色：取**占比最大扇区**的颜色（占比相同时取先出现者）。
Color? centerCapColorOf(List<PieArc> arcs) {
  if (arcs.isEmpty) return null;
  var best = arcs.first;
  for (final a in arcs) {
    if (a.ratio > best.ratio) best = a;
  }
  return best.color;
}

/// 普通饼图 + 环绕标签 + 两段折线引导线（自绘 v11）：
/// - **扇区白缝**：相邻扇区之间用白色细线分隔
/// - 起始角：**最大扇区从 12 点开始**顺时针展开
/// - 标签：按扇区**垂直位置**排序（[layoutSideSlots]）→ 保序 + 行高自适应间距 + 整组居中 + 动态图高
/// - **标签文字与引线颜色跟随扇区颜色**
/// - 引导线：**水平段（贴标签）+ 斜线段（连到扇区外沿）**
/// - **中心实心圆**：覆盖扇区在圆心汇聚处的白色接缝
/// - 占比 < 1% 的极小扇区**只画引线与端点圆点、不画文字**；金额为 0 的扇区不画不标
class LabeledPieChart extends StatelessWidget {
  const LabeledPieChart({
    super.key,
    required this.data,
    this.height = 220,
    this.labelThreshold = 0,
  });

  final List<({String name, double value, Color color})> data;

  /// 基准图高（标签多时会自动加高）。
  final double height;

  /// 低于该占比的扇区不标注（默认 0 = 全部标注）。
  final double labelThreshold;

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
    final counts = _sideCounts();
    final chartHeight = pieChartHeightFor(
      maxSideLabels: math.max(counts.left, counts.right),
      baseHeight: height,
      // 行高按**当前设备字体实测**（不再是常量 16），否则在行高偏大的设备上
      // 图高不足 → 标签压叠。
      lineHeight: _measuredLineHeight(),
    );
    return SizedBox(
      width: double.infinity,
      height: chartHeight,
      child: CustomPaint(painter: _PiePainter(data, labelThreshold)),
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
  _PiePainter(this.data, this.labelThreshold);

  final List<({String name, double value, Color color})> data;
  final double labelThreshold;

  static const double _colGap = 22; // 饼边缘 → 标签锚点列

  @override
  void paint(Canvas canvas, Size size) {
    final arcs = buildPieArcs(data, labelThreshold: labelThreshold);
    if (arcs.isEmpty) return;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final top = 8.0;
    final bottom = math.max(top, size.height - 8.0);
    final span = bottom - top;

    bool sideOf(double mid) => math.cos(mid) >= 0;

    // ② 字号自适应（仅极端情况缩小）：只统计**参与文字标注**的弧
    var fontSize = _baseFontSize;
    late List<TextPainter> painters; // 与 arcs 一一对应
    var colW = 0.0;
    while (true) {
      painters = [
        for (final a in arcs) _layout(a.text, fontSize, a.color)
      ];
      colW = 0;
      for (var i = 0; i < arcs.length; i++) {
        if (!arcs[i].showLabel) continue;
        colW = math.max(colW, painters[i].width);
      }
      colW = math.min(colW, math.max(12.0, size.width / 2 - 30));

      var ok = true;
      for (final side in const [true, false]) {
        final idxs = <int>[
          for (var i = 0; i < arcs.length; i++)
            if (arcs[i].showLabel &&
                sideOf(arcs[i].start + arcs[i].sweep / 2) == side)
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

    // ③ 饼半径
    final radius = math.max(
      12.0,
      math.min(size.width / 2 - colW - _colGap - 8, size.height / 2 - 8),
    );
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // ④ 画饼 + 白缝分隔线
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }
    final sepPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = arcs.length > 12 ? 1.0 : 1.5;
    for (final a in arcs) {
      if (a.sweep < 0.004) continue; // 极小扇区不分割，避免整片被白线吃掉
      final ang = a.start;
      final inner = 0.18 * radius; // 从靠近中心处起画，避免中心出现白点
      canvas.drawLine(
        Offset(cx + math.cos(ang) * inner, cy + math.sin(ang) * inner),
        Offset(
            cx + math.cos(ang) * (radius + 1), cy + math.sin(ang) * (radius + 1)),
        sepPaint,
      );
    }

    // ④' 中心实心圆：覆盖扇区在圆心汇聚处的白色接缝，视觉更整洁
    final capColor = centerCapColorOf(arcs);
    if (capColor != null) {
      canvas.drawCircle(Offset(cx, cy), radius * 0.18, Paint()..color = capColor);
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

    // ⑥ 槽位布局：按扇区**垂直位置**排序 → 保序 + 行高自适应 + 整组居中。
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

  TextPainter _layout(String text, double fontSize, Color color) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontSize: fontSize, color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.labelThreshold != labelThreshold;
}
