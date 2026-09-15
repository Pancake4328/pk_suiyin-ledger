import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/label_slot_layout.dart';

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

  group('实测行高加固（十五期 F8）', () {
    test('实测行高变大（22）时槽位间距 ≥ 该行高（不重叠不变量）', () {
      final naturalY = <double>[150, 152, 154, 156, 158, 160];
      final heights = List<double>.filled(6, 22);
      final y = layoutSideSlots(
        naturalY: naturalY,
        heights: heights,
        top: 8,
        bottom: 800,
      );
      final sorted = List<double>.of(y)..sort();
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i] - sorted[i - 1], greaterThanOrEqualTo(22),
            reason: '第 $i 个标签间距小于实测行高 22 → 会压叠');
      }
      expect(sorted.first, greaterThanOrEqualTo(8));
      expect(sorted.last, lessThanOrEqualTo(800));
    });

    test('实测行高变大后，可用高度随之增大（单调不减）', () {
      final h16 = pieChartHeightFor(maxSideLabels: 10, lineHeight: 16);
      final h22 = pieChartHeightFor(maxSideLabels: 10, lineHeight: 22);
      final h30 = pieChartHeightFor(maxSideLabels: 10, lineHeight: 30);
      expect(h22, greaterThanOrEqualTo(h16));
      expect(h22, greaterThan(h16));
      expect(h30, greaterThanOrEqualTo(h22));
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

  group('智能引导线：能直就直、不交叉、不进入圆盘（十一期修订 v13）', () {
    const center = Offset(200, 160);
    const radius = 90.0;

    test('直线可行时只返回两点（不弯折）', () {
      final rim = center + const Offset(-1, -0.2) * (radius + 1 + 10);
      final path = leaderPathSmart(
        center: center,
        radius: radius,
        rim: rim,
        anchor: const Offset(40, 148),
        right: false,
      );
      expect(path.length, 2);
    });

    test('360 度全方向 × 左右侧 × 多档落差：折线始终不进入圆盘', () {
      for (var deg = 0; deg < 360; deg += 5) {
        final rad = deg * math.pi / 180;
        final rim = center + Offset(math.cos(rad), math.sin(rad)) * (radius + 1 + 10);
        for (final right in const [true, false]) {
          for (final y in const [50.0, 110.0, 160.0, 210.0, 270.0]) {
            final anchor = Offset(right ? 340 : 60, y);
            final path = leaderPathSmart(
              center: center,
              radius: radius,
              rim: rim,
              anchor: anchor,
              right: right,
            );
            final dists = leaderSegmentMinDistances(path: path, center: center);
            for (final d in dists) {
              expect(d, greaterThanOrEqualTo(radius + 5),
                  reason: '角度 $deg 侧 $right 落差 $y 进入圆盘（$d）');
            }
          }
        }
      }
    });

    test('同侧相邻扇区的引导线两两不交叉', () {
      // 左侧上半弧的 7 个相邻扇区（自然 y 从下到上），标签 y 保序排列
      final rims = <Offset>[
        for (var k = 0; k < 7; k++)
          center +
              Offset(
                math.cos(math.pi + 0.18 * k),
                math.sin(math.pi + 0.18 * k),
              ) *
                  (radius + 1 + 10),
      ];
      final anchors = <Offset>[
        for (var k = 0; k < 7; k++) Offset(60, 300 - 30.0 * k),
      ];
      final paths = <List<Offset>>[
        for (var k = 0; k < 7; k++)
          leaderPathSmart(
            center: center,
            radius: radius,
            rim: rims[k],
            anchor: anchors[k],
            right: false,
          ),
      ];
      // 两两检查各段是否相交（共享端点视为不相交）
      for (var i = 0; i < paths.length; i++) {
        for (var j = i + 1; j < paths.length; j++) {
          for (var a = 1; a < paths[i].length; a++) {
            for (var b = 1; b < paths[j].length; b++) {
              final p1 = paths[i][a - 1];
              final p2 = paths[i][a];
              final p3 = paths[j][b - 1];
              final p4 = paths[j][b];
              expect(_segmentsCross(p1, p2, p3, p4), isFalse,
                  reason: '第 $i 条线的第 $a 段与第 $j 条线的第 $b 段交叉');
            }
          }
        }
      }
      // 同时仍不进入圆盘
      for (final p in paths) {
        for (final d in leaderSegmentMinDistances(path: p, center: center)) {
          expect(d, greaterThanOrEqualTo(radius + 5));
        }
      }
    });
  });

  group('扇形起点（十一期修订 v14）', () {
    test('最大扇区从 9 点方向开始（起始角 = pi）', () {
      final ratios = <double>[0.494, 0.240, 0.142, 0.124];
      final starts = pieArcStarts(ratios: ratios, maxIndex: 0);
      expect(starts[0], closeTo(math.pi, 1e-9)); // 9 点方向
      // 相邻扇区首尾相接
      expect(starts[1], closeTo(math.pi + ratios[0] * math.pi * 2, 1e-9));
      expect(starts[3], closeTo(math.pi + (ratios[0] + ratios[1] + ratios[2]) * math.pi * 2, 1e-9));
    });

    test('最大扇区不在首位时同样从其自身开始铺开', () {
      final ratios = <double>[0.1, 0.5, 0.4];
      final starts = pieArcStarts(ratios: ratios, maxIndex: 1);
      expect(starts[1], closeTo(math.pi, 1e-9));
      expect(starts[2], closeTo(math.pi + 0.5 * math.pi * 2, 1e-9));
      expect(starts[0], closeTo(math.pi + 0.9 * math.pi * 2, 1e-9));
    });
  });

  group('按真实饼图几何：引线全程离圆边 >= 5px（十一期 v15）', () {
    const center = Offset(200, 160);
    const radius = 90.0;
    const colGap = 22.0;

    test('360 度 × 左右侧 × 多档落差：起点外移 6px + 安全间距 10px 后全程 >= 半径+5', () {
      for (var deg = 0; deg < 360; deg += 5) {
        final rad = deg * math.pi / 180;
        final rim = center +
            Offset(math.cos(rad), math.sin(rad)) * (radius + 6); // 起点外移 6px
        for (final right in const [true, false]) {
          final colX = right
              ? center.dx + radius + colGap
              : center.dx - radius - colGap;
          for (final y in const [40.0, 100.0, 160.0, 220.0, 280.0]) {
            final anchor = Offset(right ? colX + 6 : colX - 6, y);
            final path = leaderPathSmart(
              center: center,
              radius: radius,
              rim: rim,
              anchor: anchor,
              right: right,
              clearance: 10,
            );
            final dists = leaderSegmentMinDistances(path: path, center: center);
            for (final d in dists) {
              expect(d, greaterThanOrEqualTo(radius + 5),
                  reason: '角度 $deg 侧 $right 落差 $y 时引线离圆边过近（$d）');
            }
          }
        }
      }
    });
  });

  group('槽位居中平移的边界安全（UI v2 修复）', () {
    test('标签组高度超过可用区间时不崩溃、保持原样', () {
      final slots = <double>[for (var i = 0; i < 20; i++) 100.0 + i * 16];
      final out = centerSlots(slots: slots, top: 8, bottom: 120);
      expect(out.length, slots.length);
      for (var i = 0; i < slots.length; i++) {
        expect(out[i], slots[i]);
      }
    });

    test('常规情况：居中且不越界、保序', () {
      final slots = <double>[150, 165, 180, 195];
      final out = centerSlots(slots: slots, top: 8, bottom: 212);
      for (var i = 1; i < out.length; i++) {
        expect(out[i], greaterThan(out[i - 1]));
      }
      expect(out.first, greaterThanOrEqualTo(8));
      expect(out.last, lessThanOrEqualTo(212));
    });

    test('首个已在上界之上时只做向下平移（不越界）', () {
      final slots = <double>[-40, -20, 0];
      final out = centerSlots(slots: slots, top: 8, bottom: 212);
      expect(out.first, greaterThanOrEqualTo(8));
      expect(out.last, lessThanOrEqualTo(212));
    });
  });

  group('上下留白严格按标签分布（十八期 F1-2）', () {
    const margin = 8.0;

    test('标签集中在下半部 → usedTop 明显小于 usedBottom，高度≈占用之和', () {
      // 9 个标签全部落在下半部（自然 y 相对圆心均为正）
      final naturalY = <double>[20, 40, 55, 70, 85, 100, 115, 130, 145];
      final heights = List<double>.filled(9, 13.5);
      final span = labelVerticalSpan(naturalY: naturalY, heights: heights);

      // 上方几乎无占用，下方占用很大
      expect(span.usedTop, lessThan(span.usedBottom));
      expect(span.usedTop, closeTo(0.0, 1e-9));
      expect(span.usedBottom, greaterThan(100));

      // 总高度严格 = usedTop + usedBottom + 2*margin（minHeight 不干预）
      final h = asymmetricChartHeight(
        usedTop: span.usedTop,
        usedBottom: span.usedBottom,
        minHeight: 0,
        margin: margin,
      );
      expect(h, closeTo(span.usedTop + span.usedBottom + 2 * margin, 1e-9));
    });

    test('上下均匀分布 → 上下留白接近相等', () {
      final naturalY = <double>[-70, -35, 35, 70];
      final heights = List<double>.filled(4, 13.5);
      final span = labelVerticalSpan(naturalY: naturalY, heights: heights);
      expect(span.usedTop, closeTo(span.usedBottom, 1e-9));
    });

    test('半径保护：算出高度小于保持半径所需高度时提升到最小高度', () {
      final h = asymmetricChartHeight(
        usedTop: 20,
        usedBottom: 30,
        minHeight: 200,
        margin: margin,
      );
      // 20 + 30 + 16 = 66 < 200 → 提升到 200
      expect(h, 200);
      expect(h, greaterThanOrEqualTo(200));
    });

    test('采纳 usedTop + usedBottom + 2*margin；下方标签多则向下扩', () {
      final symmetric = asymmetricChartHeight(
        usedTop: 60,
        usedBottom: 60,
        minHeight: 100,
        margin: margin,
      );
      final bottomHeavy = asymmetricChartHeight(
        usedTop: 30,
        usedBottom: 120,
        minHeight: 100,
        margin: margin,
      );
      expect(symmetric, 60 + 60 + 2 * margin);
      expect(bottomHeavy, 30 + 120 + 2 * margin);
      expect(bottomHeavy, greaterThan(symmetric));
      // 圆心按上方所需定位：上方占用少 → 圆心更靠上 → 下方留白更多
      final cySymmetric = asymmetricChartCenterY(usedTop: 60, margin: margin);
      final cyBottomHeavy = asymmetricChartCenterY(usedTop: 30, margin: margin);
      expect(cyBottomHeavy, margin + 30);
      expect(cyBottomHeavy, lessThan(cySymmetric));
    });
  });
}

/// 两线段是否**真交叉**（共端点不算）。
bool _segmentsCross(Offset p1, Offset p2, Offset p3, Offset p4) {
  if (p1 == p3 || p1 == p4 || p2 == p3 || p2 == p4) return false;
  double cross(Offset a, Offset b, Offset c) =>
      (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);
  final d1 = cross(p3, p4, p1);
  final d2 = cross(p3, p4, p2);
  final d3 = cross(p1, p2, p3);
  final d4 = cross(p1, p2, p4);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
      ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}
