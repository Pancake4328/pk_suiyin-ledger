import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_scaffold.dart';

void main() {
  testWidgets('AppScaffold(floatingNav: true) 为内容预留悬浮胶囊留白', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AppScaffold(
        floatingNav: true,
        title: '测试',
        children: [SizedBox(height: 40)],
      ),
    ));

    final list = tester.widget<ListView>(find.byType(ListView));
    final padding = list.padding! as EdgeInsets;
    expect(
      padding.bottom,
      greaterThanOrEqualTo(AppTokens.navFloatingInset),
      reason: '底部留白必须不小于悬浮胶囊留白，否则内容会被胶囊遮挡',
    );
  });

  testWidgets('AppScaffold(floatingNav: false) 不加额外底部留白', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AppScaffold(
        title: '测试',
        children: [SizedBox(height: 40)],
      ),
    ));

    final list = tester.widget<ListView>(find.byType(ListView));
    final padding = list.padding! as EdgeInsets;
    expect(padding.bottom, lessThan(AppTokens.navFloatingInset));
  });
}
