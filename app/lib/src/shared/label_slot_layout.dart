import 'dart:math' as math;
import 'dart:ui';

/// 上下留白按标签分布**严格非对称**分配所需的图高（十八期 F1-2）。
///
/// 目标高度 = 上方需要 [usedTop] + 下方需要 [usedBottom] + 上下各 [margin]，
/// **不再保留任何对称基数**造成的额外空白。
/// **半径保护**：若目标高度小于「保持半径所需高度」[minHeight]，则提升到
/// [minHeight]，避免因收紧留白把环/饼压小到不可读。
double asymmetricChartHeight({
  required double usedTop,
  required double usedBottom,
  required double minHeight,
  double margin = 8,
}) {
  final needed = usedTop + usedBottom + 2 * margin;
  return math.max(needed, minHeight);
}

/// 由一组标签的**自然 y**（相对圆心，向下为正）与各自行高，求整组相对圆心的
/// 纵向实际占用（[usedTop] / [usedBottom]，均非负；十八期 F1-2）。
///
/// 会按自然 y 排序并按行高撑开（保序、不重叠），因此：
/// - 标签集中在下半部 → [usedTop] 很小甚至为 0，[usedBottom] 很大；
/// - 上下均匀 → 上下占用接近相等。
///
/// 调用方据此让图表上下留白**严格随标签分布变化**。
({double usedTop, double usedBottom}) labelVerticalSpan({
  required List<double> naturalY,
  required List<double> heights,
}) {
  final n = naturalY.length;
  assert(heights.length == n, '自然位置与高度数量必须一致');
  if (n == 0) return (usedTop: 0.0, usedBottom: 0.0);
  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) => naturalY[a].compareTo(naturalY[b]));
  final sortedY = <double>[for (final i in order) naturalY[i]];
  final sortedH = <double>[for (final i in order) heights[i]];
  // 无界区间下按行高撑开（不压缩），保留标签组的真实纵向分布。
  final placed = distributeLabelSlots(
    naturalY: sortedY,
    heights: sortedH,
    top: double.negativeInfinity,
    bottom: double.infinity,
  );
  var minTop = double.infinity;
  var maxBottom = double.negativeInfinity;
  for (var k = 0; k < n; k++) {
    minTop = math.min(minTop, placed[k] - sortedH[k] / 2);
    maxBottom = math.max(maxBottom, placed[k] + sortedH[k] / 2);
  }
  return (
    usedTop: math.max(0.0, -minTop),
    usedBottom: math.max(0.0, maxBottom),
  );
}

/// 非对称分配下的圆心 y（十七期 F1）：上方标签占用 + [margin]。
///
/// 下方标签多（[usedTop] 小、[usedBottom] 大）时圆心下移，让下方留出更多空间；
/// 上方标签少时圆心随之上移，不浪费顶部空白。
double asymmetricChartCenterY({required double usedTop, double margin = 8}) =>
    margin + usedTop;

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
  final first = slots.first;
  final last = slots.last;
  final target = (top + bottom) / 2 - (first + last) / 2;
  // 合法平移区间：首个不少于 top、末尾不超过 bottom
  final lower = top - first;
  final upper = bottom - last;
  // 标签组高度超过可用区间时不可平移（保持原样，由槽位分配保证不重叠）
  if (lower > upper) return slots;
  final shift = target.clamp(lower, upper);
  return [for (final s in slots) s + shift];
}

/// 单侧标签槽位的**完整布局**（十一期热修四 v10）：
/// 1. 按**自然 y 升序**排序（= 扇区的垂直位置，**不能按角度**，否则左侧顺序会反转导致引导线交叉）
/// 2. 调 [distributeLabelSlots] 保序分配（行高自适应、不叠字）
/// 3. 调 [centerSlots] 整组居中（利用上下空间）
///
/// 返回值与**传入顺序一一对应**（内部排序不影响调用方索引）。
///
/// [center] = true（默认）时整组居中到 [top, bottom]；十八期 F1-2 起画笔改用
/// `center: false`，让标签保留真实纵向分布，上下留白随之非对称。
///
/// 不变量：若 naturalY[i] < naturalY[j]，则返回 y[i] <= y[j]（**垂直同序 → 引导线不交叉**）。
List<double> layoutSideSlots({
  required List<double> naturalY,
  required List<double> heights,
  required double top,
  required double bottom,
  bool center = true,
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
  final slots =
      center ? centerSlots(slots: placed, top: top, bottom: bottom) : placed;
  final out = List<double>.filled(n, 0);
  for (var k = 0; k < order.length; k++) {
    out[order[k]] = slots[k];
  }
  return out;
}

/// 引导线折线（十一期热修五 v12）：**全程绕开饼图圆盘**，绝不压在扇区上。
///
/// 返回四点多段折线：[扇区外沿点, 径向段终点, 水平段终点, 标签锚点]
/// 1. 径向段：沿扇区方向从 [rim] 外移 [radialLen]（必然在饼外）
/// 2. 水平段：水平走到「标签带内边」x（必然在饼外；因径向终点比圆盘在该 y 处的边缘更靠外）
/// 3. 短斜段：在标签带内（宽度 [innerInset]）斜走到标签锚点（标签带整体在饼图外）
///
/// 不变量：折线上任意一点到 [center] 的距离 >= [radius]（一般还留出 [clearance] 的视觉间距）。
List<Offset> leaderPathFor({
  required Offset center,
  required double radius,
  required Offset rim,
  required bool right,
  required double labelY,
  required double colX,
  double radialLen = 12,
  double innerInset = 12,
  double clearance = 0,
}) {
  final v = rim - center;
  final d = v.distance;
  final dir = d == 0 ? const Offset(1, 0) : v / d;
  final a = center + dir * (radius + radialLen);
  final innerX = right ? colX - innerInset : colX + innerInset;
  final direct = <Offset>[rim, a, Offset(innerX, a.dy), Offset(colX, labelY)];
  if (leaderSegmentMinDistances(path: direct, center: center)
      .every((m) => m >= radius + clearance)) {
    return direct;
  }
  // 扇区与标签分居圆盘两侧时，水平段会横穿圆盘：改为「先径向出饼、再绕行
  // 圆盘上下边缘、最后回到标签带」的折线（扇区侧与标签带 x 都恒在饼外）。
  final s = a.dx >= center.dx ? 1.0 : -1.0;
  final farX = center.dx + s * (radius + radialLen);
  final safeY = a.dy <= center.dy
      ? center.dy - radius - radialLen
      : center.dy + radius + radialLen;
  return <Offset>[
    rim,
    Offset(farX, a.dy),
    Offset(farX, safeY),
    Offset(innerX, safeY),
    Offset(colX, labelY),
  ];
}

/// 折线上各段到圆心的最短距离（供测试断言"不进入圆盘"）。
List<double> leaderSegmentMinDistances({
  required List<Offset> path,
  required Offset center,
}) {
  final out = <double>[];
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1];
    final b = path[i];
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    var t = 0.0;
    if (len2 > 0) {
      final ac = center - a;
      t = ((ac.dx * ab.dx + ac.dy * ab.dy) / len2).clamp(0.0, 1.0);
    }
    final p = a + ab * t;
    out.add((p - center).distance);
  }
  return out;
}

/// 点到线段的最短距离。
double _segMinDist(Offset a, Offset b, Offset p) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final ap = p - a;
  final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / len2).clamp(0.0, 1.0);
  final proj = a + ab * t;
  return (p - proj).distance;
}

/// 智能引导线（十一期修订 v13）：**能直就直，必要时才折，折点各自独立**。
///
/// 1. 若 [rim] → [anchor] 的**直线**不进入饼图圆盘 → 直接返回 2 点直线
/// 2. 否则沿扇区射线**外移**（最多 [maxOutward]），取**最小的**外移量使「折点 → 标签」直线不进入圆盘 → 返回 3 点折线
///    （每条线各自搜索自己的折点位置 → 折点自然错开，不会挤在同一条竖线上）
/// 3. 再不行 → 退回三段折线 [leaderPathFor]（径向 + 水平 + 标签带内短斜段，必然在圆盘外）
///
/// 不变量：返回折线上任意一点到 [center] 的距离 >= [radius]（一般还留出 [clearance] 的视觉间距）。
List<Offset> leaderPathSmart({
  required Offset center,
  required double radius,
  required Offset rim,
  required Offset anchor,
  required bool right,
  double radialLen = 12,
  double innerInset = 12,
  double maxOutward = 56,
  double clearance = 10,
  double tolerance = 0.5,
}) {
  final v = rim - center;
  final d = v.distance;
  final dir = d == 0 ? const Offset(1, 0) : v / d;

  // ① 能直就直
  if (_segMinDist(rim, anchor, center) >= radius + clearance) {
    return <Offset>[rim, anchor];
  }
  // ② 沿射线外移，取最小可行偏移（折点各不相同）
  for (var t = 4.0; t <= maxOutward; t += 2.0) {
    final b = center + dir * (radius + t);
    if (_segMinDist(b, anchor, center) >= radius + clearance) {
      return <Offset>[rim, b, anchor];
    }
  }
  // ③ 兜底：三段折线（必然在圆盘外）
  return leaderPathFor(
    center: center,
    radius: radius,
    rim: rim,
    right: right,
    labelY: anchor.dy,
    colX: anchor.dx,
    radialLen: radialLen,
    innerInset: innerInset,
    clearance: clearance,
  );
}

/// 各扇区起始角（十一期修订 v14）：最大扇区从 [startAngle] 开始，顺时针依次铺开。
/// 返回数组与传入 ratios 索引一一对应；[maxIndex] 为最大占比扇区下标。
/// 默认 [startAngle] = math.pi → 即以**9 点方向**为起点（角度定义：0 = 3 点，顺时针递增）。
List<double> pieArcStarts({
  required List<double> ratios,
  required int maxIndex,
  double startAngle = math.pi,
}) {
  final n = ratios.length;
  if (n == 0) return const <double>[];
  final out = List<double>.filled(n, 0);
  var cursor = startAngle;
  for (var k = 0; k < n; k++) {
    final i = (maxIndex + k) % n;
    out[i] = cursor;
    cursor += ratios[i] * math.pi * 2;
  }
  return out;
}
