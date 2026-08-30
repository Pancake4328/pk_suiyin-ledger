import 'package:flutter/material.dart';

/// 简单时间范围选择组件：本月/上月切换 + 显示当前区间。
/// 自定义区间留 M2.6 扩展。
class TimeRangeSelector extends StatefulWidget {
  const TimeRangeSelector({super.key, this.initialMonth, this.onMonthChanged});

  /// 初始月份（可选，默认当前月）。
  final DateTime? initialMonth;

  /// 选中月份变化回调（返回该月 1 日的 DateTime）。
  final ValueChanged<DateTime>? onMonthChanged;

  @override
  State<TimeRangeSelector> createState() => _TimeRangeSelectorState();
}

class _TimeRangeSelectorState extends State<TimeRangeSelector> {
  late final DateTime _thisMonth;
  late DateTime _month;

  String get _label => '${_month.year}年${_month.month}月';

  @override
  void initState() {
    super.initState();
    final base = widget.initialMonth ?? DateTime.now();
    _thisMonth = DateTime(base.year, base.month);
    _month = _thisMonth;
  }

  void _select(DateTime month) {
    setState(() => _month = month);
    widget.onMonthChanged?.call(month);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '时间区间：$_label',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'this', label: Text('本月')),
              ButtonSegment(value: 'last', label: Text('上月')),
            ],
            selected: {_month == _thisMonth ? 'this' : 'last'},
            onSelectionChanged: (selection) {
              _select(
                selection.first == 'this'
                    ? _thisMonth
                    : DateTime(_thisMonth.year, _thisMonth.month - 1),
              );
            },
          ),
        ],
      ),
    );
  }
}