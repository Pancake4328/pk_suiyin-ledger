import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// 三十六期 F5：可「点选常显」的折线图。
///
/// 背景：fl_chart 默认 [LineTouchData.handleBuiltInTouches] = true 时，tooltip 只在
/// 按住期间显示，松手即消失（用户反馈"点了没内容"）。本组件改为：
/// - 点一下：选中最近的数据点并**常显** tooltip（可同时显示同 X 的多条线）；
/// - 再点同一个点：取消选中；
/// - 点图表空白处：取消选中；
/// - 父级重建（切粒度/区间）时由调用方换 key 或该组件自然随数据变化重置。
///
/// 所有折线图（收支趋势 / 净值趋势 / 账户详情 / 资产页）统一走本组件，
/// 避免各图各写一套触摸逻辑（"禁止平行实现"纪律）。
class PersistentLineChart extends StatefulWidget {
  const PersistentLineChart({
    super.key,
    required this.data,
    this.onSelectionChanged,
  });

  /// 基础图表数据；`lineTouchData.touchTooltipData` 由调用方提供文案。
  final LineChartData data;

  /// 选中点变化回调（null = 已取消选中），供外部联动（如显示说明行）。
  final ValueChanged<List<LineBarSpot>?>? onSelectionChanged;

  @override
  State<PersistentLineChart> createState() => _PersistentLineChartState();
}

class _PersistentLineChartState extends State<PersistentLineChart> {
  List<LineBarSpot>? _selected;

  static bool _sameSpots(List<LineBarSpot> a, List<LineBarSpot> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].barIndex != b[i].barIndex || a[i].spotIndex != b[i].spotIndex) {
        return false;
      }
    }
    return true;
  }

  void _handleTouch(FlTouchEvent event, LineTouchResponse? response) {
    // 只处理"点击结束"：拖动/长按不改变常显状态，并把触摸交给系统滚动。
    if (event is! FlTapUpEvent) return;
    final spots = response?.lineBarSpots;
    setState(() {
      if (spots == null || spots.isEmpty) {
        _selected = null;
      } else if (_selected != null && _sameSpots(_selected!, spots)) {
        _selected = null;
      } else {
        _selected = List<LineBarSpot>.of(spots);
      }
    });
    widget.onSelectionChanged?.call(_selected);
  }

  @override
  void didUpdateWidget(covariant PersistentLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 数据条数变化（切粒度/区间）→ 选中点失效，清空避免错位。
    final oldMaxX = oldWidget.data.maxX;
    if (oldMaxX != widget.data.maxX) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.data;
    final baseTouch = base.lineTouchData;
    return LineChart(
      base.copyWith(
        showingTooltipIndicators: _selected == null
            ? const <ShowingTooltipIndicators>[]
            : <ShowingTooltipIndicators>[
                ShowingTooltipIndicators(List<LineBarSpot>.of(_selected!)),
              ],
        lineTouchData: baseTouch.copyWith(
          enabled: true,
          handleBuiltInTouches: false,
          touchCallback: _handleTouch,
        ),
      ),
    );
  }
}
