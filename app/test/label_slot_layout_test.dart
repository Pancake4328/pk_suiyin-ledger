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
}
