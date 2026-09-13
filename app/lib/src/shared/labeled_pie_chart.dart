import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 普通饼图 + 外部标签 + 折线引导线（自绘 v7）：
/// - 起始角：**最大扇区居中于 12 点**
/// - 标签分**左/右两列**（列位置固定，左列右对齐、右列左对齐）
/// - 引导线：弧边缘径向小段 → **扇形发散斜线**直达该标签锚点（不再有共用竖线）
/// - **同侧标签单调阶梯分配**：按扇区角度保序 → 保证最小行距 → **整组平移**（不再逐个 clamp）
///   → 结构上不可能叠字，且线条不会交叉
/// - **全量标注**；**金额为 0 的扇区不画不标**（占比四舍五入 0.0% 但金额非 0 的照常显示）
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

/// 单个标签的锚点信息（y 会被阶梯分配算法调整）。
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
  static const double _minLabelGap = 12; // 最小行距（≥ 字号高度，防叠字）
  static const double _radialLen = 9;
  static const double _elbowLen = 14;

  @override
  void paint(Canvas canvas, Size size) {
    // 过滤金额为 0 的扇区
    final items = data.where((d) => d.value != 0 && d.value.isFinite).toList();
    final total = items.fold<double>(0, (s, d) => s + d.value.abs());
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;

    // ① 扇区（按绝对值占比；最大扇区居中于 12 点）
    final ratios = [for (final d in items) d.value.abs() / total];
    var maxIndex = 0;
    for (var i = 1; i < ratios.length; i++) {
      if (ratios[i] > ratios[maxIndex]) maxIndex = i;
    }
    var start = -math.pi / 2 - ratios[maxIndex] * math.pi;

    // ② 预排版文字（决定标签列宽）
    final arcs =
        <({double start, double sweep, double ratio, Color color, String text})>[];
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

    // ⑤ 标签锚点（左/右两列）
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

    // ⑥ 同侧单调阶梯分配：按角度保序 + 最小行距 + **整组平移**（不再逐个 clamp → 不会叠字）
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList()
        ..sort((a, b) => a.angle.compareTo(b.angle));
      if (list.isEmpty) continue;
      final top = 8.0;
      final bottom = math.max(top, size.height - 8.0);
      if (list.length == 1) {
        list.first.y = list.first.y.clamp(top, bottom);
        continue;
      }
      final span = bottom - top;
      var gap = _minLabelGap;
      if ((list.length - 1) * gap > span) {
        gap = span / (list.length - 1);
      }
      // 保序推开（正向）
      for (var i = 1; i < list.length; i++) {
        if (list[i].y - list[i - 1].y < gap) {
          list[i].y = list[i - 1].y + gap;
        }
      }
      // 整组平移（不改变相对间距）
      final overflow = list.last.y - bottom;
      if (overflow > 0) {
        for (final l in list) {
          l.y -= overflow;
        }
      }
      final under = top - list.first.y;
      if (under > 0) {
        for (final l in list) {
          l.y += under;
        }
      }
    }

    // ⑦ 画引导线（径向段 + 扇形斜线）→ 末端圆点 → 标签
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
