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

  group('极小扇区与中心实心圆（十五期 F7/F8）', () {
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

    test('占比 < 1% 的弧不显示文字（3 条），其余 7 条照常标注', () {
      final arcs = buildPieArcs(data);
      expect(arcs.length, 10);
      expect(arcs.where((a) => a.showLabel).length, 7);
      expect(arcs.where((a) => !a.showLabel).length, 3);
      // 恰好 1.0% 仍显示文字（阈值 ≥ 1%）
      final onePercent =
          arcs.firstWhere((a) => a.ratio >= 0.0099 && a.ratio <= 0.0101);
      expect(onePercent.showLabel, isTrue);
    });

    test('中心实心圆取占比最大扇区的颜色', () {
      final arcs = buildPieArcs(data);
      final maxArc =
          arcs.reduce((a, b) => a.ratio >= b.ratio ? a : b);
      expect(maxArc.color, const Color(0xFFF44336));
      expect(centerCapColorOf(arcs), const Color(0xFFF44336));
    });

    test('空数据时中心圆颜色为 null（不绘制）', () {
      expect(centerCapColorOf(buildPieArcs(const [])), isNull);
    });
  });
}
