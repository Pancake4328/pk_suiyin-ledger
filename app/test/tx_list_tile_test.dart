import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/ui/tx_list_tile.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('有备注 → 标题显示备注', (tester) async {
    await tester.pumpWidget(wrap(const TxListTile(
      timeText: '20:33', amountText: '-¥18.50', note: '午饭', fallbackTitle: '吃饭',
    )));
    expect(find.text('午饭'), findsOneWidget);
  });

  testWidgets('无备注 → 标题显示 fallbackTitle（该笔分类名/子分类名）', (tester) async {
    await tester.pumpWidget(wrap(const TxListTile(
      timeText: '20:33', amountText: '-¥18.50', note: '', fallbackTitle: '餐饮/午饭',
    )));
    expect(find.text('餐饮/午饭'), findsOneWidget);
    expect(find.text('未分类'), findsNothing);
  });

  testWidgets('无备注且无分类 → 标题兜底为「未分类」', (tester) async {
    await tester.pumpWidget(wrap(const TxListTile(
      timeText: '20:33', amountText: '-¥18.50', note: '   ', fallbackTitle: '',
    )));
    expect(find.text('未分类'), findsOneWidget);
  });

  testWidgets('副标题 = 时间 + 追加内容（账户与余额）', (tester) async {
    await tester.pumpWidget(wrap(const TxListTile(
      timeText: '20:33', amountText: '-¥18.50', note: '午饭',
      fallbackTitle: '吃饭', subtitleSuffix: '微信  ¥-591.62',
    )));
    final sub = tester.widget<Text>(
      find.descendant(of: find.byType(TxListTile), matching: find.byType(Text)).at(1),
    );
    expect(sub.data, contains('20:33'));
    expect(sub.data, contains('微信'));
    expect(sub.data, contains('-591.62'));
  });

  testWidgets('无 subtitleSuffix → 副标题只有时间', (tester) async {
    await tester.pumpWidget(wrap(const TxListTile(
      timeText: '19:02', amountText: '+¥0.01', note: '红包', fallbackTitle: '其他',
    )));
    final sub = tester.widget<Text>(
      find.descendant(of: find.byType(TxListTile), matching: find.byType(Text)).at(1),
    );
    expect(sub.data, '19:02');
  });
}
