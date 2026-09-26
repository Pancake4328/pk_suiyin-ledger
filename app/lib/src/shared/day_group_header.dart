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
/// 金额整体挪到了屏幕**水平居中** —— 用户澄清这是理解错了。三十期 F2 恢复为：
/// **横向铺满整行**，日期靠左、合计靠右（与更早版本一致）；字号（titleSmall / 12）
/// 与文本色沿用原口径不变。
///
/// 三十一期 F1（I1/D2/D3）：以「图一」为基准**只压上留白**——此前上留白(6)大于
/// 下留白(2) 使文字偏下。现改为**固定高度**（`AppTokens.dayHeaderHeight`，低于
/// 旧版 28）并在行内**上下居中**，上下留白相等、文字上下不紧贴，隔断更紧凑。
///
/// 三十二期 F1（I1/D2）：用户第三次纠正——①日期字号比下方分类标题还大 ✗，
/// 恢复为**小一档**（`fontGroupTitle = 13` < 分类标题 `fontTileTitle = 14.5`），
/// 金额沿用原版相对比例（`fontTileSubtitle = 12`）；②日期/金额的左右起点与卡片
/// 边界对齐 ✗，恢复原版**左右内缩**（`AppTokens.dayHeaderInset = 16`，与卡片圆角
/// `radiusCard = 20` 相称）；横向仍**日期靠左 / 金额靠右铺满可用宽度**。
///
/// ③「缩小 9-26 与 9-25 中间那一段」：把固定高度在**原版 28 基础上再压到 22**
/// （明显更矮），并在条内**纵向居中**；同时去掉四页消费处卡片额外的下边距，
/// 让日头条自身（22）承担相邻两卡之间的间隔 —— 日期/金额正好落在两卡之间居中。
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
    // 固定紧凑高度：靠 Row 的 crossAxisAlignment.center 把两行文字在隔断内
    // 上下居中（上留白 = 下留白），不再用非对称的 top/bottom padding。
    return SizedBox(
      height: AppTokens.dayHeaderHeight,
      child: Padding(
        // 三十二期 F1：内容相对卡片左右边界再向内一点（恢复历史内缩 16）。
        padding:
            const EdgeInsets.symmetric(horizontal: AppTokens.dayHeaderInset),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              day,
              style: const TextStyle(
                // 日期比下方分类标题（fontTileTitle 14.5）小一档。
                fontSize: AppTokens.fontGroupTitle,
                fontWeight: FontWeight.w600,
                color: AppTokens.textSecondary,
              ),
            ),
            const Spacer(),
            Text(
              totalText,
              style: const TextStyle(
                fontSize: AppTokens.fontTileSubtitle,
                color: AppTokens.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
