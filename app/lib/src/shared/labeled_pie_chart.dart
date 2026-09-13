import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'label_slot_layout.dart';

/// 普通饼图 + 外部标签 + 引导线（自绘 v9）：
/// - **动态图高**：标签多时自动加高框（[pieChartHeightFor]），不再硬塞进固定高度
/// - 起始角：**最大扇区居中于 12 点**
/// - 标签分左右两列；槽位由 [distributeLabelSlots] **保序 + 行高自适应**分配，再经 [centerSlots] **整组居中**
///   → 标签同时利用上下空间，结构上不可能叠字
/// - 引导线：弧边缘径向小段 → 一条直达标签锚点的折线 → 末端圆点
/// - **全量标注**；金额为 0 的扇区不画不标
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

  /// 统计左右两侧各有多少个需要标注的扇区（用于估算所需高度）。
  ({int left, int right}) _sideCounts() {
    final items = data.where((d) => d.value != 0 && d.value.isFinite).toList();
    final total = items.fold<double>(0, (s, d) => s + d.value.abs());
    if (total <= 0) return (left: 0, right: 0);
    final ratios = [for (final d in items) d.value.abs() / total];
    var maxIndex = 0;
    for (var i = 1; i < ratios.length; i++) {
      if (ratios[i] > ratios[maxIndex]) maxIndex = i;
    }
    var start = -math.pi / 2 - ratios[maxIndex] * math.pi;
    var left = 0;
    var right = 0;
    for (final r in ratios) {
      final sweep = r * math.pi * 2;
      final mid = start + sweep / 2;
      if (math.cos(mid) >= 0) {
        right++;
      } else {
        left++;
      }
      start += sweep;
    }
    return (left: left, right: right);
  }

  @override
  Widget build(BuildContext context) {
    final counts = _sideCounts();
    final chartHeight = pieChartHeightFor(
      maxSideLabels: math.max(counts.left, counts.right),
      baseHeight: height,
    );
    return SizedBox(
      width: double.infinity,
      height: chartHeight,
      child: CustomPaint(painter: _PiePainter(data, labelThreshold)),
    );
  }
}

/// 单个标签的锚点信息。
class _Label {
  _Label({
    required this.right,
    required this.angle,
    required this.y,
    required this.p0,
    required this.p1,
    required this.colX,
    required this.painter,
    required this.color,
  });

  final bool right;
  final double angle;
  double y;
  final Offset p0;
  final Offset p1;
  final double colX;
  final TextPainter painter;
  final Color color;
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.data, this.labelThreshold);

  final List<({String name, double value, Color color})> data;
  final double labelThreshold;

  static const double _baseFontSize = 9;
  static const double _minFontSize = 7;
  static const double _radialLen = 12; // 径向小段
  static const double _colGap = 22; // 饼边缘 → 标签锚点列

  @override
  void paint(Canvas canvas, Size size) {
    final items = data.where((d) => d.value != 0 && d.value.isFinite).toList();
    final total = items.fold<double>(0, (s, d) => s + d.value.abs());
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final ratios = [for (final d in items) d.value.abs() / total];
    var maxIndex = 0;
    for (var i = 1; i < ratios.length; i++) {
      if (ratios[i] > ratios[maxIndex]) maxIndex = i;
    }
    var start = -math.pi / 2 - ratios[maxIndex] * math.pi;

    final arcs =
        <({double start, double sweep, double ratio, Color color, String text})>[];
    for (var i = 0; i < items.length; i++) {
      final sweep = ratios[i] * math.pi * 2;
      arcs.add((
        start: start,
        sweep: sweep,
        ratio: ratios[i],
        color: items[i].color,
        text: '${_shortName(items[i].name)} '
            '${(ratios[i] * 100).toStringAsFixed(1)}%',
      ));
      start += sweep;
    }

    final top = 8.0;
    final bottom = math.max(top, size.height - 8.0);
    final span = bottom - top;

    bool sideOf(double mid) => math.cos(mid) >= 0;

    // ① 字号自适应（仅在极端情况下才缩小）
    var fontSize = _baseFontSize;
    late List<TextPainter> painters;
    var colW = 0.0;
    while (true) {
      painters = [for (final a in arcs) _layout(a.text, fontSize)];
      colW = 0;
      for (final tp in painters) {
        colW = math.max(colW, tp.width);
      }
      colW = math.min(colW, math.max(12.0, size.width / 2 - 30));

      var ok = true;
      for (final side in const [true, false]) {
        final idxs = <int>[
          for (var i = 0; i < arcs.length; i++)
            if (sideOf(arcs[i].start + arcs[i].sweep / 2) == side) i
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

    // ② 饼半径：左右各留「标签列 + 引导线」空间
    final radius = math.max(
      12.0,
      math.min(size.width / 2 - colW - _colGap - 8, size.height / 2 - 8),
    );
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // ③ 画饼
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }

    // ④ 标签锚点
    final labels = <_Label>[];
    for (var i = 0; i < arcs.length; i++) {
      final a = arcs[i];
      if (a.ratio < labelThreshold) continue;
      final mid = a.start + a.sweep / 2;
      final dirX = math.cos(mid);
      final dirY = math.sin(mid);
      final right = dirX >= 0;
      labels.add(_Label(
        right: right,
        angle: mid,
        y: cy + dirY * (radius + _radialLen),
        p0: Offset(cx + dirX * (radius - 3), cy + dirY * (radius - 3)),
        p1: Offset(cx + dirX * (radius + _radialLen),
            cy + dirY * (radius + _radialLen)),
        colX: right ? cx + radius + _colGap : cx - radius - _colGap,
        painter: painters[i],
        color: a.color,
      ));
    }

    // ⑤ 保序分配槽位（行高自适应）+ 整组居中（用上上下两侧空间）
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList()
        ..sort((a, b) => a.angle.compareTo(b.angle));
      if (list.isEmpty) continue;
      final ys = distributeLabelSlots(
        naturalY: [for (final l in list) l.y],
        heights: [for (final l in list) l.painter.height + 2],
        top: top,
        bottom: bottom,
      );
      final centered = centerSlots(slots: ys, top: top, bottom: bottom);
      for (var i = 0; i < list.length; i++) {
        list[i].y = centered[i];
      }
    }

    // ⑥ 引导线 + 末端圆点 + 标签
    final linePaint = Paint()..strokeWidth = 1.0;
    for (final l in labels) {
      linePaint.color = l.color.withValues(alpha: 0.85);
      canvas.drawLine(l.p0, l.p1, linePaint);
      final anchor = Offset(l.colX, l.y);
      canvas.drawLine(l.p1, anchor, linePaint);
      canvas.drawCircle(anchor, 1.8, Paint()..color = l.color);

      final tx = l.right ? l.colX + 6 : l.colX - 6 - l.painter.width;
      final ty = (l.y - l.painter.height / 2)
          .clamp(1.0, math.max(1.0, size.height - l.painter.height - 1.0))
          .toDouble();
      final safeTx = tx
          .clamp(2.0, math.max(2.0, size.width - l.painter.width - 2.0))
          .toDouble();
      l.painter.paint(canvas, Offset(safeTx, ty));
    }
  }

  TextPainter _layout(String text, double fontSize) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontSize: fontSize, color: Colors.black87),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  String _shortName(String name) =>
      name.length > 6 ? '${name.substring(0, 6)}…' : name;

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.labelThreshold != labelThreshold;
}
