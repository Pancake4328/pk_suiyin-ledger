import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/ui/persistent_line_chart.dart';

/// 三十六期 F5：折线图"点一下选中并常显，再点取消"。
void main() {
  LineChartData buildData() {
    final bar = LineChartBarData(
      spots: const [FlSpot(0, 10), FlSpot(1, 20), FlSpot(2, 15)],
      color: Colors.blue,
    );
    return LineChartData(
      minX: 0,
      maxX: 2,
      minY: 0,
      maxY: 25,
      lineBarsData: [bar],
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipItems: (spots) => [
            for (final s in spots) LineTooltipItem('${s.y}', const TextStyle()),
          ],
        ),
      ),
    );
  }

  TouchLineBarSpot spotAt(LineChartData data, int spotIndex) => TouchLineBarSpot(
        data.lineBarsData.first,
        0,
        data.lineBarsData.first.spots[spotIndex],
        0,
      );

  List<ShowingTooltipIndicators> currentIndicators(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data.showingTooltipIndicators;

  LineTouchResponse responseWith(TouchLineBarSpot? spot) => LineTouchResponse(
        touchLocation: Offset.zero,
        touchChartCoordinate: Offset.zero,
        lineBarSpots: spot == null ? null : [spot],
      );

  void fireTap(WidgetTester tester, LineTouchResponse response) {
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    chart.data.lineTouchData.touchCallback!(
      FlTapUpEvent(TapUpDetails(kind: PointerDeviceKind.touch)),
      response,
    );
  }

  testWidgets('点一下 → 常显；再点同点 → 取消；点空白 → 取消', (tester) async {
    final data = buildData();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 200,
            child: PersistentLineChart(data: data),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(currentIndicators(tester), isEmpty, reason: '初始无常显 tooltip');
    // 关闭 fl_chart 内建按住行为，改由我们的行点击常显
    expect(
      tester.widget<LineChart>(find.byType(LineChart)).data.lineTouchData.handleBuiltInTouches,
      isFalse,
    );

    // ① 点第 2 个点 → 常显
    fireTap(tester, responseWith(spotAt(data, 1)));
    await tester.pump();
    expect(currentIndicators(tester), hasLength(1));
    expect(currentIndicators(tester).first.showingSpots.first.spotIndex, 1);

    // ② 再点同一个点 → 取消
    fireTap(tester, responseWith(spotAt(data, 1)));
    await tester.pump();
    expect(currentIndicators(tester), isEmpty);

    // ③ 点另一个点 → 切换选中
    fireTap(tester, responseWith(spotAt(data, 2)));
    await tester.pump();
    expect(currentIndicators(tester).first.showingSpots.first.spotIndex, 2);

    // ④ 点空白 → 取消
    fireTap(tester, responseWith(null));
    await tester.pump();
    expect(currentIndicators(tester), isEmpty);
    expect(find.byType(PersistentLineChart), findsOneWidget);
  });

  testWidgets('选中点变化回调（用于外部联动）', (tester) async {
    final data = buildData();
    final selected = <List<LineBarSpot>?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 200,
            child: PersistentLineChart(
              data: data,
              onSelectionChanged: selected.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    fireTap(tester, responseWith(spotAt(data, 0)));
    await tester.pump();
    fireTap(tester, responseWith(spotAt(data, 0)));
    await tester.pump();
    expect(selected, hasLength(2));
    expect(selected[0], hasLength(1));
    expect(selected[1], isNull, reason: '再点同点会取消选中');
  });

  test('所有折线图都接入 PersistentLineChart（禁止裸 LineChart）', () {
    final files = [
      'lib/src/features/reports/trend_chart.dart',
      'lib/src/features/accounts/net_worth_trend_screen.dart',
      'lib/src/features/accounts/account_detail_screen.dart',
      'lib/src/features/accounts/assets_screen.dart',
    ];
    for (final f in files) {
      final src = File(f).readAsStringSync();
      expect(src.contains('PersistentLineChart('), isTrue,
          reason: '$f 未接入 PersistentLineChart');
      final stripped = src.replaceAll('PersistentLineChart(', '');
      expect(RegExp(r'\bLineChart\(').hasMatch(stripped), isFalse,
          reason: '$f 仍有裸 LineChart（会退化为"按住才显示"）');
    }
  });
}
