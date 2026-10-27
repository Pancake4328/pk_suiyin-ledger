import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// 三十六期 F6：可「点选常显」的柱状图（与 PersistentLineChart 同一交互约定）。
///
/// - 点某一组柱子：该组所有柱子常显 tooltip；
/// - 再点同一组 / 点空白：取消；
/// - 拖动不拦截，交给外层滚动。
class PersistentBarChart extends StatefulWidget {
  const PersistentBarChart({super.key, required this.data});

  final BarChartData data;

  @override
  State<PersistentBarChart> createState() => _PersistentBarChartState();
}

class _PersistentBarChartState extends State<PersistentBarChart> {
  int? _selectedGroup;

  void _handleTouch(FlTouchEvent event, BarTouchResponse? response) {
    if (event is! FlTapUpEvent) return;
    final spot = response?.spot;
    setState(() {
      if (spot == null) {
        _selectedGroup = null;
      } else if (_selectedGroup == spot.touchedBarGroupIndex) {
        _selectedGroup = null;
      } else {
        _selectedGroup = spot.touchedBarGroupIndex;
      }
    });
  }

  @override
  void didUpdateWidget(covariant PersistentBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.barGroups.length != widget.data.barGroups.length) {
      _selectedGroup = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.data;
    final groups = <BarChartGroupData>[
      for (var i = 0; i < base.barGroups.length; i++)
        _withIndicators(base.barGroups[i], selected: i == _selectedGroup),
    ];
    return BarChart(
      BarChartData(
        alignment: base.alignment,
        maxY: base.maxY,
        minY: base.minY,
        gridData: base.gridData,
        borderData: base.borderData,
        titlesData: base.titlesData,
        barGroups: groups,
        barTouchData: base.barTouchData.copyWith(
          enabled: true,
          handleBuiltInTouches: false,
          touchCallback: _handleTouch,
        ),
      ),
    );
  }

  static BarChartGroupData _withIndicators(
    BarChartGroupData group, {
    required bool selected,
  }) {
    return BarChartGroupData(
      x: group.x,
      groupVertically: group.groupVertically,
      barsSpace: group.barsSpace,
      barRods: group.barRods,
      showingTooltipIndicators: selected
          ? [for (var i = 0; i < group.barRods.length; i++) i]
          : const [],
    );
  }
}
