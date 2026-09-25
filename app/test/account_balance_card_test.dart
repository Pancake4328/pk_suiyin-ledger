import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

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

  testWidgets('无卡面：保持默认样式，卡片为 1.45 展示比例，余额+备注齐全', (tester) async {
    await tester.pumpWidget(wrap(AccountBalanceCard(
      account: brief(note: '工资卡'),
    )));
    await tester.pumpAndSettle();

    // 二十九期 F3 / D3：卡面去掉账户名（页面标题/其它区块不受影响）。
    expect(find.text('招商银行储蓄卡'), findsNothing);
    expect(find.text('¥328.00'), findsOneWidget);
    expect(find.text('工资卡'), findsOneWidget);
    expect(find.byType(Image), findsNothing, reason: '无卡面不渲染图片');

    // 二十九期 F3 / D4：余额字号升档到 AppTokens.fontBalanceHero（34）。
    final balanceText = tester.widget<Text>(find.text('¥328.00'));
    expect(balanceText.style?.fontSize, AppTokens.fontBalanceHero);
    expect(AppTokens.fontBalanceHero, 34);

    final size = tester.getSize(find.byType(AccountBalanceCard));
    expect(size.width / size.height, closeTo(accountCardAspectRatio, 0.01));
  });

  testWidgets('有卡面：渲染图片铺满，卡片保持 1.45 展示比例，且不显示账户名', (tester) async {
    final face = await solidPng(tester, const Color(0xFF11324D));
    await tester.pumpWidget(wrap(AccountBalanceCard(account: brief(face: face))));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('招商银行储蓄卡'), findsNothing);
    final size = tester.getSize(find.byType(AccountBalanceCard));
    expect(size.width / size.height, closeTo(accountCardAspectRatio, 0.01));
  });

  test('遮罩渐变：0 = 全透明、100 = 最浓；建议值按亮度分档（二十九期 F6）', () {
    final g0 = faceMaskGradient(isDark: true, opacity: 0);
    expect(g0.colors.first.a, 0.0);
    expect(g0.colors.last.a, 0.0);

    final g100 = faceMaskGradient(isDark: true, opacity: 100);
    expect(g100.colors.first.a, 1.0);

    final light100 = faceMaskGradient(isDark: false, opacity: 100);
    expect(light100.colors.first.a, 1.0);

    // 按亮度给建议下限（深 55 / 浅 72），null 按深色。
    expect(suggestedFaceMaskOpacity(0.1), darkFaceMinMaskOpacity);
    expect(suggestedFaceMaskOpacity(0.9), lightFaceMinMaskOpacity);
    expect(suggestedFaceMaskOpacity(null), darkFaceMinMaskOpacity);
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
