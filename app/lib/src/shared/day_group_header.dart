import 'package:flutter/material.dart';

/// 按天分组的日头（账单页 / 账户二级页 / 分类流水页共用）：
/// 左侧为日期，右侧为当日合计文案（如 +12.00 / -35.50）。
class DayGroupHeader extends StatelessWidget {
  const DayGroupHeader({
    super.key,
    required this.day,
    required this.totalText,
  });

  /// 日期文本（yyyy-MM-dd）。
  final String day;

  /// 当日合计文案（已含正负号）。
  final String totalText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(
        children: [
          Text(day, style: Theme.of(context).textTheme.titleSmall),
          const Spacer(),
          Text(
            totalText,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
