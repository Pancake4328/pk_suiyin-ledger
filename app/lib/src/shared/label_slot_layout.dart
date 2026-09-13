import 'dart:math' as math;

/// 标签槽位分配（纯函数，便于单测；十一期饼图热修 v8）。
///
/// 输入：同侧标签的**自然 y**（已按扇区角度升序）、各自**文字高度**、可用上下边界。
/// 输出：调整后的 y 列表，满足：
/// 1. **严格保序**（不改动相对顺序 → 同侧引导线不交叉）
/// 2. 相邻两标签间距 ≥ 两者半高之和 + 2（**文字不可能重叠**，与字体行高无关）
/// 3. 全部落在 [top, bottom] 内；空间不足时**等比压缩**间距并**整组平移**（绝不塌缩到同一 y）
List<double> distributeLabelSlots({
  required List<double> naturalY,
  required List<double> heights,
  required double top,
  required double bottom,
}) {
  final n = naturalY.length;
  assert(heights.length == n, '自然位置与高度数量必须一致');
  if (n == 0) return const <double>[];
  if (n == 1) return <double>[naturalY.first.clamp(top, bottom)];

  final span = math.max(0.0, bottom - top);
  final y = List<double>.of(naturalY);

  /// 相邻标签最小间距：两者半高之和 + 2（保证字形不接触）
  double requiredGap(int i) => heights[i - 1] / 2 + heights[i] / 2 + 2;

  var total = 0.0;
  for (var i = 1; i < n; i++) {
    total += requiredGap(i);
  }
  var scale = 1.0;
  if (total > span && total > 0) {
    scale = span / total;
  }

  // 保序推进
  for (var i = 1; i < n; i++) {
    final gap = requiredGap(i) * scale;
    if (y[i] - y[i - 1] < gap) {
      y[i] = y[i - 1] + gap;
    }
  }
  // 整组平移：末尾不超出下界
  final overflow = y.last - bottom;
  if (overflow > 0) {
    for (var i = 0; i < n; i++) {
      y[i] -= overflow;
    }
  }
  // 整组平移：首个不小于上界
  final under = top - y.first;
  if (under > 0) {
    for (var i = 0; i < n; i++) {
      y[i] += under;
    }
  }
  return y;
}

/// 饼图所需最小高度（十一期热修三 v9）：
/// 标签多时**把框加高**（而不是把字号压小），让标签列排得下。
/// [maxSideLabels]：左右两侧中标签较多的一侧数量；[lineHeight]：单行标签占高（含行距）。
double pieChartHeightFor({
  required int maxSideLabels,
  double baseHeight = 220,
  double lineHeight = 16,
  double minPieDiameter = 140,
  double padding = 20,
}) {
  if (maxSideLabels <= 1) return baseHeight;
  final labelsNeed = maxSideLabels * lineHeight;
  final needed = padding * 2 + math.max(labelsNeed, minPieDiameter);
  return math.max(baseHeight, needed);
}

/// 把一组已分配好的槽位**整组居中**到 [top, bottom] 区间（十一期热修三 v9）：
/// 让标签同时利用**上下两侧**空间（此前只会往下堆，导致下半部拥挤）。
List<double> centerSlots({
  required List<double> slots,
  required double top,
  required double bottom,
}) {
  if (slots.length <= 1) return slots;
  final centerTop = slots.first;
  final centerBottom = slots.last;
  final groupCenter = (centerTop + centerBottom) / 2;
  var shift = (top + bottom) / 2 - groupCenter;
  // 保证平移后仍在界内
  final maxUp = centerTop - top; // 允许上移量（正数表示可上移）
  final maxDown = bottom - centerBottom; // 允许下移量（正数表示可下移）
  shift = shift.clamp(-maxUp, maxDown);
  return [for (final s in slots) s + shift];
}

/// 单侧标签槽位的**完整布局**（十一期热修四 v10）：
/// 1. 按**自然 y 升序**排序（= 扇区的垂直位置，**不能按角度**，否则左侧顺序会反转导致引导线交叉）
/// 2. 调 [distributeLabelSlots] 保序分配（行高自适应、不叠字）
/// 3. 调 [centerSlots] 整组居中（利用上下空间）
///
/// 返回值与**传入顺序一一对应**（内部排序不影响调用方索引）。
///
/// 不变量：若 naturalY[i] < naturalY[j]，则返回 y[i] <= y[j]（**垂直同序 → 引导线不交叉**）。
List<double> layoutSideSlots({
  required List<double> naturalY,
  required List<double> heights,
  required double top,
  required double bottom,
}) {
  final n = naturalY.length;
  assert(heights.length == n, '自然位置与高度数量必须一致');
  if (n == 0) return const <double>[];
  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) => naturalY[a].compareTo(naturalY[b]));
  final sortedY = <double>[for (final i in order) naturalY[i]];
  final sortedH = <double>[for (final i in order) heights[i]];
  final placed = distributeLabelSlots(
    naturalY: sortedY,
    heights: sortedH,
    top: top,
    bottom: bottom,
  );
  final centered = centerSlots(slots: placed, top: top, bottom: bottom);
  final out = List<double>.filled(n, 0);
  for (var k = 0; k < order.length; k++) {
    out[order[k]] = centered[k];
  }
  return out;
}
