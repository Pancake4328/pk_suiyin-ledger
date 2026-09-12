import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 普通饼图 + 外部标签 + **折线**引导线（自绘 v4）：
/// - 完整圆饼（扇区间无 gap，普通饼图观感）
/// - 引导线为**两段折线**：弧边缘沿中心角外伸一小段 → 折向标签锚点（斜/水平）→ 标签贴在末端
/// - **所有扇区均标注**「名称 占比%」（labelThreshold 默认 0 表示不过滤）
/// - 标签防重叠：同侧标签按锚点纵向排序后逐级错开（最小行距 11px），并夹在画布内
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

/// 单个标签的锚点信息（y 可被防重叠算法调整）。
class _Label {
  _Label({
    required this.right,
    required this.y,
    required this.lineEndX,
    required this.text,
    required this.color,
    required this.p1,
  });

  final bool right;
  double y;
  final double lineEndX;
  final String text;
  final Color color;
  final Offset p1;
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.data, this.labelThreshold);

  final List<({String name, double value, Color color})> data;
  final double labelThreshold;

  static const double _labelFontSize = 9;
  static const double _minLabelGap = 11;
  static const double _radialLen = 10;
  static const double _elbowLen = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final total = data.fold<double>(0, (s, d) => s + d.value);
    if (total <= 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;
    // 饼半径：四周预留折线 + 标签空间
    final radius = math.min(
      math.max(10.0, size.width / 2 - _elbowLen - 8),
      math.max(10.0, size.height / 2 - _radialLen - _labelFontSize),
    );
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);

    // 第一遍：画饼（无 gap）
    var start = -math.pi / 2;
    final arcs = <({double start, double sweep, double ratio, Color color, String name})>[];
    for (final d in data) {
      final sweep = (d.value / total) * math.pi * 2;
      arcs.add((
        start: start,
        sweep: sweep,
        ratio: d.value / total,
        color: d.color,
        name: d.name,
      ));
      start += sweep;
    }
    for (final a in arcs) {
      canvas.drawArc(rect, a.start, a.sweep, true, Paint()..color = a.color);
    }

    // 第二遍：计算折线端点与标签锚点
    final labels = <_Label>[];
    for (final a in arcs) {
      if (a.ratio < labelThreshold) continue;
      final mid = a.start + a.sweep / 2;
      final dirX = math.cos(mid);
      final dirY = math.sin(mid);
      final p0 = Offset(cx + dirX * (radius - 3), cy + dirY * (radius - 3));
      final p1 = Offset(
          cx + dirX * (radius + _radialLen), cy + dirY * (radius + _radialLen));
      final right = dirX >= 0;
      labels.add(_Label(
        right: right,
        y: p1.dy,
        lineEndX: p1.dx + (right ? _elbowLen : -_elbowLen),
        text: '${_shortName(a.name)} ${(a.ratio * 100).toStringAsFixed(1)}%',
        color: a.color,
        p1: p1,
      ));
      // 绘制径向段（弧边缘 → 外伸）
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..color = a.color.withValues(alpha: 0.85)
          ..strokeWidth = 1.0,
      );
    }

    // 第三遍：同侧标签防重叠（正向推开 + 反向兜底 + 夹边界）
    for (final side in const [true, false]) {
      final list = labels.where((l) => l.right == side).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      for (var i = 1; i < list.length; i++) {
        if (list[i].y - list[i - 1].y < _minLabelGap) {
          list[i].y = list[i - 1].y + _minLabelGap;
        }
      }
      for (var i = list.length - 2; i >= 0; i--) {
        if (list[i + 1].y - list[i].y < _minLabelGap) {
          list[i].y = list[i + 1].y - _minLabelGap;
        }
      }
      final top = _labelFontSize / 2 + 1;
      final bottom = size.height - _labelFontSize / 2 - 1;
      for (final l in list) {
        l.y = l.y.clamp(top, bottom);
      }
    }

    // 第四遍：绘制折线第二段 + 末端圆点 + 标签文字
    for (final l in labels) {
      final end = Offset(l.lineEndX, l.y);
      canvas.drawLine(
        l.p1,
        end,
        Paint()
          ..color = l.color.withValues(alpha: 0.85)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(end, 1.6, Paint()..color = l.color);

      final tp = TextPainter(
        text: TextSpan(
          text: l.text,
          style: const TextStyle(fontSize: _labelFontSize, color: Colors.black87),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final anchorX = l.right ? l.lineEndX + 3 : l.lineEndX - 3 - tp.width;
      final tx = anchorX.clamp(2.0, size.width - tp.width - 2.0);
      final ty = (l.y - tp.height / 2).clamp(1.0, size.height - tp.height - 1.0);
      tp.paint(canvas, Offset(tx, ty));
    }
  }

  String _shortName(String name) =>
      name.length > 6 ? '${name.substring(0, 6)}…' : name;

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.labelThreshold != labelThreshold;
}
