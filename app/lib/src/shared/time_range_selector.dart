import 'package:flutter/material.dart';

import 'app_theme.dart';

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

/// 时间范围预设
enum RangePreset { week, month, year, custom }

/// 解析后的范围（含首尾日，左闭右开由调用方按需处理）
class DateRange {
  const DateRange({
    required this.start,
    required this.end,
    required this.preset,
  });

  final DateTime start;
  final DateTime end;
  final RangePreset preset;
}

/// 依据 [preset] 解析出默认范围（custom 返回当天起至今）。
///
/// - 周：本周一 00:00 ~ [now]
/// - 月：本月 1 号 00:00 ~ [now]
/// - 年：1 月 1 号 00:00 ~ [now]
DateRange resolveRange(RangePreset preset, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  switch (preset) {
    case RangePreset.week:
      final monday = DateTime(now.year, now.month, now.day - (today.weekday - 1));
      return DateRange(start: monday, end: now, preset: preset);
    case RangePreset.month:
      return DateRange(
        start: DateTime(now.year, now.month),
        end: now,
        preset: preset,
      );
    case RangePreset.year:
      return DateRange(start: DateTime(now.year), end: now, preset: preset);
    case RangePreset.custom:
      return DateRange(start: today, end: now, preset: preset);
  }
}

/// 范围选择组件：周 / 月 / 年 / 自定义（起止日期）。
class RangePresetSelector extends StatelessWidget {
  const RangePresetSelector({
    super.key,
    required this.range,
    required this.onChanged,
  });

  /// 当前范围，用于高亮选中项。
  final DateRange range;

  /// 范围变化回调。
  final ValueChanged<DateRange> onChanged;

  static const _labels = ['周', '月', '年', '自定义'];

  Future<void> _pickCustom(BuildContext context) async {
    final now = DateTime.now();
    final defaultStart = range.preset == RangePreset.custom
        ? range.start
        : resolveRange(RangePreset.month, now).start;
    final start = await showDatePicker(
      context: context,
      initialDate: defaultStart.isAfter(now) ? now : defaultStart,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      helpText: '选择开始日期',
    );
    if (start == null || !context.mounted) return;
    final defaultEnd =
        range.preset == RangePreset.custom ? range.end : now;
    final end = await showDatePicker(
      context: context,
      initialDate: defaultEnd.isBefore(start) ? start : defaultEnd,
      firstDate: start,
      lastDate: now,
      helpText: '选择结束日期',
    );
    if (end == null) return;
    onChanged(DateRange(
      start: DateTime(start.year, start.month, start.day),
      end: DateTime(end.year, end.month, end.day, 23, 59, 59),
      preset: RangePreset.custom,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PillTabs(
      items: _labels,
      selectedIndex: RangePreset.values.indexOf(range.preset),
      onChanged: (i) {
        final preset = RangePreset.values[i];
        if (preset == RangePreset.custom) {
          _pickCustom(context);
        } else {
          onChanged(resolveRange(preset, DateTime.now()));
        }
      },
    );
  }
}