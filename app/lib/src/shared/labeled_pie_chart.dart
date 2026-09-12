import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 普通饼图 + 外部标签 + 折线引导线（自绘 v5）：
/// - 完整圆饼（扇区间无 gap，普通饼图观感）
/// - 标签按扇区中心角分到**左/右两列**（列位置固定），避免标签压住饼图
/// - 引导线为两段折线：弧边缘沿中心角外伸 → 折向本侧标签列的锚点 → 末端圆点 + 标签
/// - **所有扇区均标注**「名称 占比%」（labelThreshold 默认 0 表示不过滤）
/// - 同列标签防重叠：按锚点纵向排序后逐级错开，并夹在画布内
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
    required this.y,
    required this.p0,
    required this.p1,
    required this.colX,
    required this.painter,
    required this.color,
  });

  final bool right;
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
  static const double _elbowLen = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final total = data.fold<double>(0, (s, d) => s + d.value);
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;

    // ① 预排版：文字宽度决定左右标签列宽
    final arcs = <({double start, double sweep, double ratio, Color color, String text})>[];
    var start = -math.pi / 2;
    for (final d in data) {
      final sweep = (d.value / total) * math.pi * 2;
      arcs.add((
        start: start,
        sweep: sweep,
        ratio: d.value / total,
        color: d.color,
        text: '${_shortName(d.name)} ${(d.value / total * 100).toStringAsFixed(1)}%',
      ));
      start += sweep;
    }
    final painters = <TextPainter>[];
    var colW = 0.0;
    for (final a in arcs) {
      final tp = _layout(a.text);
      painters.add(tp);
      colW = math.max(colW, tp.width);
    }
    colW = math.min(colW, math.max(12.0, size.width / 2 - 14));

    // ② 饼半径：左右各留「标签列 + 折线」空间
    final radius = math.max(
      14.0,
      math.min(size.width / 2 - colW - 16, size.height / 2 - 8),
    );
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // ③ 画饼（无 gap）
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }

    // ④ 生成左右两列标签锚点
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
        y: cy + dirY * (radius + _radialLen),
        p0: Offset(cx + dirX * (radius - 3), cy + dirY * (radius - 3)),
        p1: Offset(cx + dirX * (radius + _radialLen),
            cy + dirY * (radius + _radialLen)),
        colX: right ? cx + radius + _elbowLen : cx - radius - _elbowLen,
        painter: painters[i],
        color: a.color,
      ));
    }

    // ⑤ 同列防重叠（正向推开 + 反向兜底 + 夹边界）
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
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

    // ⑥ 画折线 + 末端圆点 + 标签文字
    final linePaint = Paint()..strokeWidth = 1.0;
    for (final l in labels) {
      linePaint.color = l.color.withValues(alpha: 0.85);
      canvas.drawLine(l.p0, l.p1, linePaint);
      final elbow = Offset(l.colX, l.y);
      canvas.drawLine(l.p1, elbow, linePaint);
      canvas.drawLine(elbow, Offset(l.colX + (l.right ? 4 : -4), l.y), linePaint);
      canvas.drawCircle(elbow, 1.6, Paint()..color = l.color);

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
