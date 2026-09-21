import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_scaffold.dart';

void main() {
  testWidgets('AppScaffold 默认左右内边距 == AppTokens.gapPage（页面边距统一口径）',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AppScaffold(title: '测试', children: [SizedBox(height: 40)]),
    ));
    final list = tester.widget<ListView>(find.byType(ListView));
    final padding = list.padding! as EdgeInsets;
    expect(padding.left, AppTokens.gapPage);
    expect(padding.right, AppTokens.gapPage);
  });

  test('页面左右边距基准为 8（二十二期 F4：为原先 16 的一半）', () {
    expect(AppTokens.gapPage, 8.0, reason: '基准值被改动时必须显式评审');
  });
}
