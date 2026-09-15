import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/labeled_pie_chart.dart';

void main() {
  testWidgets('LabeledPieChart：多分类（含极小占比）渲染不抛异常', (tester) async {
    final data = <({String name, double value, Color color})>[
      (name: '餐饮', value: 3200, color: const Color(0xFFF44336)),
      (name: '交通', value: 1800, color: const Color(0xFFFF9800)),
      (name: '住房', value: 2500, color: const Color(0xFFFFC107)),
      (name: '购物', value: 1500, color: const Color(0xFF4CAF50)),
      (name: '娱乐', value: 900, color: const Color(0xFF2196F3)),
      (name: '医疗', value: 60, color: const Color(0xFF3F51B5)),
      (name: '学习', value: 35, color: const Color(0xFF9C27B0)),
      (name: '通讯', value: 20, color: const Color(0xFF009688)),
      (name: '宠物', value: 12, color: const Color(0xFF795548)),
      (name: '其他杂项', value: 8, color: const Color(0xFF607D8B)),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: LabeledPieChart(data: data, height: 240),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('LabeledPieChart：单分类与空数据均不抛异常', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: LabeledPieChart(
              data: [(name: '餐饮', value: 100, color: Color(0xFFF44336))],
              height: 200,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: LabeledPieChart(data: [], height: 200),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  group('极小扇区文字标签（十六期 F3：恢复全部标注）', () {
    final data = <({String name, double value, Color color})>[
      (name: '餐饮', value: 3000, color: const Color(0xFFF44336)),
      (name: '交通', value: 2500, color: const Color(0xFFFF9800)),
      (name: '住房', value: 2000, color: const Color(0xFFFFC107)),
      (name: '购物', value: 1000, color: const Color(0xFF4CAF50)),
      (name: '娱乐', value: 800, color: const Color(0xFF2196F3)),
      (name: '医疗', value: 500, color: const Color(0xFF3F51B5)),
      (name: '学习', value: 100, color: const Color(0xFF9C27B0)), // 恰好 1.0%
      (name: '通讯', value: 50, color: const Color(0xFF009688)), // 0.5%
      (name: '宠物', value: 30, color: const Color(0xFF795548)), // 0.3%
      (name: '其他', value: 20, color: const Color(0xFF607D8B)), // 0.2%
    ];

    test('所有弧均显示文字标签（含 0.0x% 的极小扇区）', () {
      final arcs = buildPieArcs(data);
      expect(arcs.length, 10);
      expect(arcs.every((a) => a.showLabel), isTrue);
      // 极小占比扇区（0.2%）也照常标注
      final tiny = arcs.firstWhere((a) => a.ratio <= 0.003);
      expect(tiny.showLabel, isTrue);
    });

    test('显式传入 labelThreshold 时低于阈值的弧不标注', () {
      final arcs = buildPieArcs(data, labelThreshold: 0.01);
      expect(arcs.firstWhere((a) => a.ratio <= 0.003).showLabel, isFalse);
      expect(arcs.firstWhere((a) => a.ratio >= 0.1).showLabel, isTrue);
    });
  });

  group('环形图几何（十七期 F1）', () {
    test('内径 = 0.55 × 外径、环宽 = 0.45 × 外径、中线半径正确', () {
      final m = pieRingMetrics(100);
      expect(m.innerRadius, closeTo(55, 1e-9));
      expect(m.ringWidth, closeTo(45, 1e-9));
      expect(m.midRadius, closeTo(77.5, 1e-9));
      // 环带正好覆盖 [内径, 外径]
      expect(m.midRadius - m.ringWidth / 2, closeTo(m.innerRadius, 1e-9));
      expect(m.midRadius + m.ringWidth / 2, closeTo(100, 1e-9));
    });

    test('自定义内径比例', () {
      final m = pieRingMetrics(80, innerRatio: 0.5);
      expect(m.innerRadius, closeTo(40, 1e-9));
      expect(m.ringWidth, closeTo(40, 1e-9));
      expect(m.midRadius, closeTo(60, 1e-9));
    });

    testWidgets('LabeledPieChart：上下标签不均衡时渲染不抛异常', (tester) async {
      final data = <({String name, double value, Color color})>[
        (name: '餐饮', value: 4000, color: const Color(0xFFF44336)),
        (name: '交通', value: 900, color: const Color(0xFFFF9800)),
        (name: '住房', value: 700, color: const Color(0xFFFFC107)),
        (name: '购物', value: 500, color: const Color(0xFF4CAF50)),
        (name: '娱乐', value: 300, color: const Color(0xFF2196F3)),
        (name: '医疗', value: 200, color: const Color(0xFF3F51B5)),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 380,
                child: LabeledPieChart(data: data, height: 220),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
