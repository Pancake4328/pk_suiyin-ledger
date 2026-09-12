import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 普通饼图 + 外部标签 + 折线引导线（自绘 v6）：
/// - **曼哈顿折线**：弧边缘 → 径向小段 → 水平到标签列 → 垂直对齐标签行 → 标签（不再斜穿，消除交叉）
/// - 起始角：**最大扇区居中于 12 点**，避免相邻小扇区群聚在同一侧
/// - 标签按扇区中心角分**左/右两列**，同侧标签**按角度保序**分配槽位（同侧不交叉）
/// - **全量标注**「名称 占比%」；**金额为 0 的扇区直接不画不标**（占比四舍五入为 0.0% 但金额非 0 的照常显示）
class LabeledPieChart extends StatelessWidget {
  const LabeledPieChart({
    super.key,
    required this.data,
    this.height = 220,
    this.labelThreshold = 0,
  });

  final List<({String name, double value, Color color})> data;

  /// 图高（宽自适应）。
  final double height;

  /// 低于该占比的扇区不标注（默认 0 = 全部标注）。
  final double labelThreshold;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(painter: _PiePainter(data, labelThreshold)),
    );
  }
}

/// 单个标签的锚点信息（y 会被防重叠算法调整）。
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

  static const double _labelFontSize = 9;
  static const double _minLabelGap = 11;
  static const double _radialLen = 9;
  static const double _elbowLen = 14;

  @override
  void paint(Canvas canvas, Size size) {
    // 过滤金额为 0 的扇区（不画不标；占比显示 0.0% 但金额非 0 的仍保留）
    final items = data.where((d) => d.value != 0 && d.value.isFinite).toList();
    final total = items.fold<double>(0, (s, d) => s + d.value.abs());
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;

    // ① 计算扇区（按绝对值占比；起始角让最大扇区居中于 12 点）
    final ratios = [for (final d in items) d.value.abs() / total];
    var maxIndex = 0;
    for (var i = 1; i < ratios.length; i++) {
      if (ratios[i] > ratios[maxIndex]) maxIndex = i;
    }
    final maxSweep = ratios[maxIndex] * math.pi * 2;
    var start = -math.pi / 2 - maxSweep / 2;

    // ② 预排版文字，决定标签列宽
    final arcs = <({double start, double sweep, double ratio, Color color, String text})>[];
    final painters = <TextPainter>[];
    var colW = 0.0;
    for (var i = 0; i < items.length; i++) {
      final sweep = ratios[i] * math.pi * 2;
      final text = '${_shortName(items[i].name)} '
          '${(ratios[i] * 100).toStringAsFixed(1)}%';
      arcs.add((
        start: start,
        sweep: sweep,
        ratio: ratios[i],
        color: items[i].color,
        text: text,
      ));
      start += sweep;
      final tp = _layout(text);
      painters.add(tp);
      colW = math.max(colW, tp.width);
    }
    colW = math.min(colW, math.max(12.0, size.width / 2 - 14));

    // ③ 饼半径：左右各留「标签列 + 折线」空间
    final radius = math.max(
      14.0,
      math.min(size.width / 2 - colW - 16, size.height / 2 - 8),
    );
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // ④ 画饼（无 gap）
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }

    // ⑤ 生成左右两列标签锚点（同侧按角度保序）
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
        colX: right ? cx + radius + _elbowLen : cx - radius - _elbowLen,
        painter: painters[i],
        color: a.color,
      ));
    }

    // ⑥ 同侧保序防重叠（按角度排序 = 按 y 排序，保序推开 → 同侧不交叉）
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList()
        ..sort((a, b) => a.angle.compareTo(b.angle));
      if (list.isEmpty) continue;
      final top = 8.0;
      final bottom = math.max(top, size.height - 8.0);
      var gap = _minLabelGap;
      if (list.length > 1 && (list.length - 1) * gap > bottom - top) {
        gap = (bottom - top) / (list.length - 1);
      }
      for (var i = 1; i < list.length; i++) {
        if (list[i].y - list[i - 1].y < gap) list[i].y = list[i - 1].y + gap;
      }
      for (var i = list.length - 2; i >= 0; i--) {
        if (list[i + 1].y - list[i].y < gap) list[i].y = list[i + 1].y - gap;
      }
      for (final l in list) {
        l.y = l.y.clamp(top, bottom);
      }
    }

    // ⑦ 曼哈顿折线：径向段 → 水平到列 → 垂直对齐标签行；再画标签
    final linePaint = Paint()..strokeWidth = 1.0;
    for (final l in labels) {
      linePaint.color = l.color.withValues(alpha: 0.85);
      canvas.drawLine(l.p0, l.p1, linePaint);
      final corner = Offset(l.colX, l.p1.dy);
      canvas.drawLine(l.p1, corner, linePaint);
      final elbow = Offset(l.colX, l.y);
      canvas.drawLine(corner, elbow, linePaint);
      canvas.drawCircle(elbow, 1.6, Paint()..color = l.color);
      canvas.drawLine(
          elbow, Offset(l.colX + (l.right ? 4 : -4), l.y), linePaint);

      final tx = l.right ? l.colX + 6 : l.colX - 6 - l.painter.width;
      final ty = (l.y - l.painter.height / 2)
          .clamp(1.0, math.max(1.0, size.height - l.painter.height - 1.0))
          .toDouble();
      l.painter.paint(canvas, Offset(tx, ty));
    }
  }

  TextPainter _layout(String text) => TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(fontSize: _labelFontSize, color: Colors.black87),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  String _shortName(String name) =>
      name.length > 6 ? '${name.substring(0, 6)}…' : name;

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.labelThreshold != labelThreshold;
}
