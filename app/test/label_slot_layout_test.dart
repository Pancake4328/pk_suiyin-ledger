import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:bookkeeping_app/src/shared/label_slot_layout.dart';

void main() {
  group('标签槽位分配（十一期饼图热修 v8）', () {
    test('同侧 13 个标签、中文行高 13.5 → 任意相邻不重叠且不越界', () {
      // 模拟真机场景：13 个标签自然位置集中在 120~170（扇区相邻 → 自然 y 几乎一样）
      final naturalY = <double>[120, 124, 128, 133, 137, 141, 146, 150, 155, 159, 163, 167, 170];
      final heights = List<double>.filled(13, 13.5);
      final y = distributeLabelSlots(
        naturalY: naturalY,
        heights: heights,
        top: 8,
        bottom: 212,
      );

      expect(y.length, 13);
      // ① 保序
      for (var i = 1; i < y.length; i++) {
        expect(y[i], greaterThan(y[i - 1]));
      }
      // ② 不重叠：相邻间距 ≥ 半高之和（此处 13.5 → ≥ 13.5）
      for (var i = 1; i < y.length; i++) {
        expect(y[i] - y[i - 1], greaterThanOrEqualTo(13.5),
            reason: '第 $i 个标签与上一个重叠');
      }
      // ③ 不越界
      expect(y.first, greaterThanOrEqualTo(8));
      expect(y.last, lessThanOrEqualTo(212));
    });

    test('标签数超出可用高度时等比压缩但绝不塌缩到同一 y', () {
      final naturalY = List<double>.generate(40, (i) => 100.0 + i * 0.2);
      final heights = List<double>.filled(40, 14);
      final y = distributeLabelSlots(
        naturalY: naturalY,
        heights: heights,
        top: 8,
        bottom: 212,
      );
      for (var i = 1; i < y.length; i++) {
        expect(y[i], greaterThan(y[i - 1]), reason: '压缩后仍必须保序且不重合');
      }
      expect(y.first, greaterThanOrEqualTo(8));
      expect(y.last, lessThanOrEqualTo(212));
    });

    test('单个标签仅做边界夹取', () {
      expect(distributeLabelSlots(naturalY: [-50], heights: [12], top: 8, bottom: 212), [8]);
      expect(distributeLabelSlots(naturalY: [999], heights: [12], top: 8, bottom: 212), [212]);
      expect(distributeLabelSlots(naturalY: const [], heights: const [], top: 8, bottom: 212), isEmpty);
    });
  });

  group('饼图高度与居中（十一期热修三 v9）', () {
    test('分类少时保持基准高度', () {
      expect(pieChartHeightFor(maxSideLabels: 1), 220);
      expect(pieChartHeightFor(maxSideLabels: 2), 220);
    });

    test('分类多时加高（不再压字号）', () {
      final h = pieChartHeightFor(maxSideLabels: 12);
      expect(h, greaterThan(220));
      // 12 行 × 16 = 192；加内边距 40 → 232
      expect(h, greaterThanOrEqualTo(232));
    });

    test('居中后仍保序且不越界', () {
      final slots = <double>[150, 165, 180, 195];
      final out = centerSlots(slots: slots, top: 8, bottom: 212);
      for (var i = 1; i < out.length; i++) {
        expect(out[i], greaterThan(out[i - 1]));
      }
      expect(out.first, greaterThanOrEqualTo(8));
      expect(out.last, lessThanOrEqualTo(212));
      // 组中心应更靠近区间中心（110）
      final center = (out.first + out.last) / 2;
      expect((center - 110).abs(), lessThan((((slots.first + slots.last) / 2) - 110).abs()));
    });
  });

  group('标签与扇形垂直同序（十一期热修四 v10）', () {
    test('左侧扇区（自然 y 从下到上）不得被反转 → 引线不交叉', () {
      // 模拟左侧：角度升序的自然 y 实际是"从下往上"（y 递减）
      // 吃饭(最下方) 630 → 猫粮猫砂 560 → 抖音月付 520 → 其他 490 → 车费 470 → 零食 455 → token 445
      final naturalY = <double>[630, 560, 520, 490, 470, 455, 445];
      final heights = List<double>.filled(7, 13.5);
      final y = layoutSideSlots(
        naturalY: naturalY,
        heights: heights,
        top: 8,
        bottom: 432,
      );

      // 垂直同序：自然位置更靠下的（数值更大）分配到的 y 也必须更大
      for (var i = 0; i < naturalY.length; i++) {
        for (var j = 0; j < naturalY.length; j++) {
          if (naturalY[i] < naturalY[j]) {
            expect(y[i], lessThanOrEqualTo(y[j]),
                reason: '第 $i 个（自然 y ${naturalY[i]}）不应排到第 $j 个（${naturalY[j]}）下方');
          }
        }
      }
      // 不叠字 + 不越界
      final sorted = List<double>.of(y)..sort();
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i] - sorted[i - 1], greaterThanOrEqualTo(13.5));
      }
      expect(sorted.first, greaterThanOrEqualTo(8));
      expect(sorted.last, lessThanOrEqualTo(432));
    });

    test('返回值与传入顺序一一对应（内部排序不改变索引）', () {
      final naturalY = <double>[300, 100, 200];
      final heights = List<double>.filled(3, 13.5);
      final y = layoutSideSlots(
        naturalY: naturalY,
        heights: heights,
        top: 8,
        bottom: 400,
      );
      expect(y.length, 3);
      expect(y[0], greaterThan(y[1])); // 自然位置最下 → 分配到的 y 最大
      expect(y[2], greaterThan(y[1]));
      final sorted = List<double>.of(y)..sort();
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i] - sorted[i - 1], greaterThanOrEqualTo(13.5));
      }
    });
  });

  group('引导线不进入饼图圆盘（十一期热修五 v12）', () {
    const center = Offset(200, 160);
    const radius = 90.0;

    test('标签与扇区垂直落差很大时，折线仍全在饼图外', () {
      // 模拟实测缺陷场景：扇区在上方，标签在左中部（原实现会切进圆盘）
      final rim = center + const Offset(-0.34, -0.94) * (radius + 1);
      final path = leaderPathFor(
        center: center,
        radius: radius,
        rim: rim,
        right: false,
        labelY: 250,
        colX: center.dx - radius - 22,
      );
      expect(path.length, 4);
      final dists = leaderSegmentMinDistances(path: path, center: center);
      for (final d in dists) {
        expect(d, greaterThanOrEqualTo(radius - 0.5),
            reason: '引导线进入饼图圆盘（离圆心仅 $d）');
      }
    });

    test('等分扫描：各方向扇区 + 大幅落差，折线始终不进入圆盘', () {
      for (var deg = 0; deg < 360; deg += 7) {
        final rad = deg * math.pi / 180;
        final rim = center +
            Offset(math.cos(rad), math.sin(rad)) * (radius + 1);
        for (final right in const [true, false]) {
          for (final labelY in const [40.0, 120.0, 200.0, 280.0]) {
            final path = leaderPathFor(
              center: center,
              radius: radius,
              rim: rim,
              right: right,
              labelY: labelY,
              colX: right
                  ? center.dx + radius + 22
                  : center.dx - radius - 22,
            );
            final dists = leaderSegmentMinDistances(path: path, center: center);
            for (final d in dists) {
              expect(d, greaterThanOrEqualTo(radius - 0.5),
                  reason: '角度 $deg 落差 $labelY 时进入圆盘（$d）');
            }
          }
        }
      }
    });
  });
}
