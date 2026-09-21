import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

void main() {
  test('收入为红、支出为绿（二十三期 F2 用户口径）', () {
    expect(AppTokens.colorForTxType('income'), AppTokens.incomeColor);
    expect(AppTokens.colorForTxType('expense'), AppTokens.expenseColor);
    // 反转语义：收入色 ≠ 支出色，且两者都不是中性色
    expect(AppTokens.incomeColor, isNot(AppTokens.expenseColor));
    expect(AppTokens.incomeColor, isNot(AppTokens.textPrimary));
    expect(AppTokens.expenseColor, isNot(AppTokens.textPrimary));
  });

  test('转账两腿按方向着色（转入=收入色，转出=支出色）', () {
    expect(AppTokens.colorForTxType('transfer_in'), AppTokens.incomeColor);
    expect(AppTokens.colorForTxType('transfer_out'), AppTokens.expenseColor);
  });

  test('调账按金额正负着色', () {
    expect(
      AppTokens.colorForTxType('adjust', amountSign: 1),
      AppTokens.incomeColor,
    );
    expect(
      AppTokens.colorForTxType('adjust', amountSign: -1),
      AppTokens.expenseColor,
    );
    expect(AppTokens.colorForTxType('adjust'), AppTokens.incomeColor);
  });

  test('结余色存在且与收入/支出色不同（黄）', () {
    expect(AppTokens.balanceColor, isNot(AppTokens.incomeColor));
    expect(AppTokens.balanceColor, isNot(AppTokens.expenseColor));
  });

  test('未知类型 → 中性文本色（不误着色）', () {
    expect(AppTokens.colorForTxType('unknown'), AppTokens.textPrimary);
  });
}
