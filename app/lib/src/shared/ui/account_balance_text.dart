import 'package:flutter/material.dart';

import '../amount_format.dart';
import '../app_theme.dart';
import 'amount_text.dart';

/// 账户余额文本（三十三期 F4）：记一笔账户行与账户选择弹层统一走本组件。
///
/// - 金额格式沿用既有 [formatFen]；负数前置 `-`，数值取绝对值（`formatFen` 不带符号）；
/// - 颜色遵循既有金额口径：账户余额属「结余」→ [AppTokens.balanceColor]（黄）；
/// - 默认 [AmountSize.body]，与条目名称同行垂直居中。
class AccountBalanceText extends StatelessWidget {
  const AccountBalanceText(
    this.balanceFen, {
    super.key,
    this.size = AmountSize.body,
  });

  /// 账户余额（分）。
  final int balanceFen;

  final AmountSize size;

  @override
  Widget build(BuildContext context) {
    final text = (balanceFen < 0 ? '-' : '') + formatFen(balanceFen.abs());
    return AmountText(text, size: size, color: AppTokens.balanceColor);
  }
}
