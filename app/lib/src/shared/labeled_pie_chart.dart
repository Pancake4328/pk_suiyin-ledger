import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 带引线标签的饼图（自绘）：每个扇区画一条折线引到饼图两侧的
/// 「名称 占比」标签；两侧标签垂直均分，避免小扇区文字重叠。
class LabeledPieChart extends StatelessWidget {
  const LabeledPieChart({super.key, required this.data, this.height = 220});

  final List<({String name, double value, Color color})> data;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(painter: _PiePainter(data)),
    );
  }
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.data);

  final List<({String name, double value, Color color})> data;

  @override
  void paint(Canvas canvas, Size size) {
    final total = data.fold<double>(0, (s, d) => s + d.value);
    if (total <= 0) return;
    const gapDeg = 3.0;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius =
        math.min(size.width / 2 - 78, size.height / 2 - 14).clamp(20.0, 300.0);
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // 收集每个扇区：路径点 + 侧别 + 槽位
    final rightLabels = <({String name, String pct, double angle, Color color})>[];
    final leftLabels = <({String name, String pct, double angle, Color color})>[];
    var start = -math.pi / 2;
    for (final d in data) {
      final sweep = (d.value / total) * (math.pi * 2 - gapDeg * math.pi / 180 * data.length);
      final paint = Paint()..color = d.color;
      canvas.drawArc(rect, start, sweep, true, paint);
      final mid = start + sweep / 2;
      final pct = (d.value * 100 / total).toStringAsFixed(1);
      final entry = (name: d.name, pct: pct, angle: mid, color: d.color);
      if (math.cos(mid) >= 0) {
        rightLabels.add(entry);
      } else {
        leftLabels.add(entry);
      }
      start += sweep + gapDeg * math.pi / 180;
    }

    final tpStyle = TextStyle(
        fontSize: 10, color: Colors.black87, fontWeight: FontWeight.w500);
    // 右侧标签（垂直均分）
    for (var i = 0; i < rightLabels.length; i++) {
      final e = rightLabels[i];
      final y = _slotY(i, rightLabels.length, size.height);
      final p0 = Offset(
          cx + math.cos(e.angle) * (radius + 8),
          cy + math.sin(e.angle) * (radius + 8));
      _drawLeader(canvas, p0, e.angle, size.width - 82, y, e.color);
      final text = TextPainter(
        text: TextSpan(text: '${e.name} ${e.pct}%', style: tpStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 74);
      text.paint(canvas, Offset(size.width - 8 - text.width, y - text.height / 2));
    }
    // 左侧标签
    for (var i = 0; i < leftLabels.length; i++) {
      final e = leftLabels[i];
      final y = _slotY(i, leftLabels.length, size.height);
      final p0 = Offset(
          cx + math.cos(e.angle) * (radius + 8),
          cy + math.sin(e.angle) * (radius + 8));
      _drawLeader(canvas, p0, e.angle, 82, y, e.color);
      final text = TextPainter(
        text: TextSpan(text: '${e.name} ${e.pct}%', style: tpStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 74);
      text.paint(canvas, Offset(8, y - text.height / 2));
    }
  }

  double _slotY(int index, int count, double height) {
    if (count <= 1) return height / 2;
    final step = (height - 20) / (count - 1);
    return 10 + step * index;
  }

  void _drawLeader(
    Canvas canvas,
    Offset p0,
    double angle,
    double labelInnerX,
    double labelY,
    Color color,
  ) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 1.2;
    // 直角折线：① 沿扇区角度径向外伸 12px → ② 水平延伸到标签列
    // → ③ 垂直短段接入标签中心高度（标准引线样式，无闭合三角）
    final ext = Offset(
        p0.dx + math.cos(angle) * 12, p0.dy + math.sin(angle) * 12);
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(ext.dx, ext.dy)
      ..lineTo(labelInnerX, ext.dy)
      ..lineTo(labelInnerX, labelY);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) => oldDelegate.data != data;
}
