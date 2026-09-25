import 'package:flutter/material.dart';

import 'amount_format.dart';
import 'app_theme.dart';

/// 当日合计文案（收入 - 支出，正数带 `+`、负数带 `-`，单位元）。
///
/// 账单页与预算流水页日头**同一口径、同一实现**（二十九期 F2：避免两套平行实现）。
String dayGroupTotalText(Iterable<({String type, int amount})> txs) {
  var income = 0;
  var expense = 0;
  for (final t in txs) {
    if (t.type == 'income') {
      income += t.amount;
    } else if (t.type == 'expense') {
      expense += t.amount;
    }
  }
  final v = income - expense;
  return '${v >= 0 ? '+' : '-'}${formatFen(v.abs())}';
}

/// 按天分组的日头（账单页 / 账户二级页 / 分类流水页 / 预算流水页共用）。
///
/// 二十九期 F1（I7/D9）：原为满宽「日期靠左 + 合计靠右」，留白过大；
/// 现收窄为**内容自适应的居中窄条**，日期与当日合计在条内居中，
/// 字号（titleSmall / 12）与文本色沿用原口径不变。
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
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: AppTokens.surfaceSunk,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(day, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 12),
              Text(
                totalText,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
