import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 金额文本尺寸档
enum AmountSize {
  /// 主展示（页面 Hero 金额）：28
  hero,

  /// 卡片主金额：20
  title,

  /// 行内金额：15
  body,
}

/// 金额文本：货币符号弱化（小一号 + 二级灰）+ 数字等宽加粗 + 三档尺寸。
///
/// 直接传入已格式化的金额字符串（如 "¥2,233.92"、"-¥12.00"），
/// 组件自动把前缀符号与数字分开排版。
class AmountText extends StatelessWidget {
  const AmountText(
    this.text, {
    super.key,
    this.size = AmountSize.title,
    this.color = AppTokens.textPrimary,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final AmountSize size;
  final Color color;
  final TextAlign textAlign;

  static const double _heroSize = 28;
  static const double _titleSize = 20;
  static const double _bodySize = 15;

  double get _valueSize => switch (size) {
        AmountSize.hero => _heroSize,
        AmountSize.title => _titleSize,
        AmountSize.body => _bodySize,
      };

  double get _symbolSize => _valueSize * 0.62;

  @override
  Widget build(BuildContext context) {
    // 前缀符号（¥ / -¥ / +¥ 等）与数字拆开
    final match = RegExp(r'^([^0-9]*)([0-9][0-9,\.]*)$').firstMatch(text);
    final symbol = match?.group(1) ?? '';
    final value = match?.group(2) ?? text;

    return RichText(
      textAlign: textAlign,
      text: TextSpan(
        style: TextStyle(color: color),
        children: [
          if (symbol.isNotEmpty)
            TextSpan(
              text: symbol,
              style: TextStyle(
                fontSize: _symbolSize,
                fontWeight: FontWeight.w600,
                color: color.withValues(alpha: 0.62),
              ),
            ),
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: _valueSize,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
