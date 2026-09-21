import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/tx_list_tile.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('两行尾部：上行金额、下行辅助文字，且辅助文字为单行省略', (tester) async {
    await tester.pumpWidget(wrap(const TxTrailingAmount(
      amountText: '-¥18.50',
      subText: '微信 ¥-591.62',
      amountColor: AppTokens.textPrimary,
    )));
    expect(find.text('-¥18.50'), findsOneWidget);
    expect(find.text('微信 ¥-591.62'), findsOneWidget);
    final sub = tester.widget<Text>(find.text('微信 ¥-591.62'));
    expect(sub.maxLines, 1);
    expect(sub.overflow, TextOverflow.ellipsis);
  });

  testWidgets('辅助文字使用分级灰（textTertiary）与 10.5 字号', (tester) async {
    await tester.pumpWidget(wrap(const TxTrailingAmount(
      amountText: '+¥50.00',
      subText: '余额 ¥-503.13',
      amountColor: AppTokens.textPrimary,
    )));
    final sub = tester.widget<Text>(find.text('余额 ¥-503.13'));
    expect(sub.style?.fontSize, 10.5);
    expect(sub.style?.color, AppTokens.textTertiary);
  });

  testWidgets('宽度受限（不超过 132）以保证长文字省略而非撑破卡片', (tester) async {
    await tester.pumpWidget(wrap(const TxTrailingAmount(
      amountText: '-¥1,234,567.89',
      subText: '微信零钱通 ¥-1,234,567.89',
      amountColor: AppTokens.textPrimary,
    )));
    final box = tester.getSize(find.byType(TxTrailingAmount));
    expect(box.width, lessThanOrEqualTo(132.0));
  });
}
