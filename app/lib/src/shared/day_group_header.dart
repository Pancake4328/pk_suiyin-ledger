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
/// 三十期 F2（I5/D3）：二十九期把它做成了「内容居中的窄药丸条」，把日期与
/// 金额整体挪到了屏幕**水平居中** —— 用户澄清这是理解错了。现恢复为：
/// **横向铺满整行**，日期靠左、合计靠右（与更早版本一致），两行文字在行内
/// **上下居中**；字号（titleSmall / 12）与文本色沿用原口径不变。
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
      // 三十期 F2（I5/D4）：压缩隔断自身上下留白（10/4 → 6/2），缩短
      // 与前后两条流水之间的纵向距离；日期与合计在行内上下居中。
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(day, style: Theme.of(context).textTheme.titleSmall),
          const Spacer(),
          Text(
            totalText,
            style: const TextStyle(
              fontSize: 12,
              color: AppTokens.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
