import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';

/// 二十八期 F2：账户余额卡（银行卡比例 + 有/无卡面 + 亮度自适应遮罩）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AccountBrief brief({Uint8List? face, int balance = 32800, String? note}) =>
      AccountBrief(
        id: 1,
        journalId: 1,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: balance,
        balance: balance,
        icon: '💳',
        color: null,
        active: true,
        note: note,
        cardFace: face,
      );

  Widget wrap(Widget child) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 317, child: child),
          ),
        ),
      );

  Future<Uint8List> solidPng(WidgetTester tester, Color color) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      const w = 48, h = 30;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..color = color,
      );
      final image = await recorder.endRecording().toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      bytes = data!.buffer.asUint8List();
    });
    return bytes;
  }

  testWidgets('无卡面：保持默认样式，卡片为银行卡比例，信息齐全', (tester) async {
    await tester.pumpWidget(wrap(AccountBalanceCard(
      account: brief(note: '工资卡'),
    )));
    await tester.pumpAndSettle();

    expect(find.text('招商银行储蓄卡'), findsOneWidget);
    expect(find.text('¥328.00'), findsOneWidget);
    expect(find.text('工资卡'), findsOneWidget);
    expect(find.byType(Image), findsNothing, reason: '无卡面不渲染图片');

    final size = tester.getSize(find.byType(AccountBalanceCard));
    expect(size.width / size.height, closeTo(accountCardAspectRatio, 0.01));
  });

  testWidgets('有卡面：渲染图片铺满，卡片保持银行卡比例', (tester) async {
    final face = await solidPng(tester, const Color(0xFF11324D));
    await tester.pumpWidget(wrap(AccountBalanceCard(account: brief(face: face))));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    final size = tester.getSize(find.byType(AccountBalanceCard));
    expect(size.width / size.height, closeTo(accountCardAspectRatio, 0.01));
  });

  testWidgets('亮度判定：纯黑 ≈ 0、纯白 ≈ 1（用于遮罩自适应）', (tester) async {
    final black = await solidPng(tester, Colors.black);
    final white = await solidPng(tester, Colors.white);

    late double lBlack;
    late double lWhite;
    await tester.runAsync(() async {
      lBlack = await averageImageLuminance(black);
      lWhite = await averageImageLuminance(white);
    });

    expect(lBlack, lessThan(darkFaceLuminanceThreshold));
    expect(lWhite, greaterThan(darkFaceLuminanceThreshold));
    expect(lBlack, closeTo(0, 0.02));
    expect(lWhite, closeTo(1, 0.02));
  });
}
