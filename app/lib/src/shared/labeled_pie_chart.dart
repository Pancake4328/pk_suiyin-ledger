import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 普通饼图 + 外部标签 + 直线引导线（自绘 v3）：
/// - 完整圆饼（扇区间无 gap 缝隙，普通饼图观感）
/// - 每扇区中心角画一条**细直线**引导线（弧边缘→沿角度外伸）
/// - 标签「名称 占比」放在引导线末端外侧（深色小字）
/// - 占比 < 阈值的小扇区不画引导线与标签（避免重叠），由外部图例兜底
class LabeledPieChart extends StatelessWidget {
  const LabeledPieChart({
    super.key,
    required this.data,
    this.height = 220,
    this.labelThreshold = 0.06,
  });

  final List<({String name, double value, Color color})> data;

  /// 图高（宽自适应）。
  final double height;

  /// 低于该占比的扇区不画引导线/标签。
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

class _PiePainter extends CustomPainter {
  _PiePainter(this.data, this.labelThreshold);

  final List<({String name, double value, Color color})> data;
  final double labelThreshold;

  @override
  void paint(Canvas canvas, Size size) {
    final total = data.fold<double>(0, (s, d) => s + d.value);
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;
    // 饼半径：两侧预留标签空间（标签沿角度外放，最多伸到边缘）
    final radius = math.min(size.width / 2 - 8, size.height / 2 - 8);
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // 第一遍：画饼（无 gap，普通饼图）
    var start = -math.pi / 2;
    final arcs = <({double start, double sweep, double ratio, Color color})>[];
    for (final d in data) {
      final sweep = (d.value / total) * math.pi * 2;
      arcs.add((start: start, sweep: sweep, ratio: d.value / total, color: d.color));
      start += sweep;
    }
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }

    // 第二遍：画引导线与标签（沿扇区中心角直线外伸）
    for (final a in arcs) {
      if (a.ratio < labelThreshold) continue; // 小扇区不标注
      final mid = a.start + a.sweep / 2;
      final dir = Offset(math.cos(mid), math.sin(mid));
      // 引导线：弧边缘(半径-2) → 外伸至半径+16
      final p0 = Offset(cx + dir.dx * (radius - 2), cy + dir.dy * (radius - 2));
      final p1 = Offset(cx + dir.dx * (radius + 16), cy + dir.dy * (radius + 16));
      canvas.drawLine(
          p0, p1,
          Paint()
            ..color = a.color.withValues(alpha: 0.85)
            ..strokeWidth = 1.0);
      // 末端小圆点
      canvas.drawCircle(p1, 1.6, Paint()..color = a.color);
      // 标签文字（沿角度线外侧）
      final pct = (a.ratio * 100).toStringAsFixed(1);
      final tp = TextPainter(
        text: TextSpan(
          text: '${_shortName(data[arcs.indexOf(a)].name)} $pct%',
          style: const TextStyle(fontSize: 9, color: Colors.black87),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final anchorX = cx + dir.dx * (radius + 26);
      final anchorY = cy + dir.dy * (radius + 26);
      // 水平居中在锚点，若超出左右边界则内收
      var tx = anchorX - tp.width / 2;
      tx = tx.clamp(2.0, size.width - tp.width - 2.0);
      tp.paint(canvas, Offset(tx, anchorY - tp.height / 2));
    }
  }

  String _shortName(String name) => name.length > 6 ? '${name.substring(0, 6)}…' : name;

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.labelThreshold != labelThreshold;
}
