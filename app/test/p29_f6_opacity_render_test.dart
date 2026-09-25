import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';

import 'support/render_helper.dart';

/// 二十九期 F6 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p29_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 生成一张深蓝渐变卡面（深色 → 白色文字/黑色遮罩分支）。
  Future<Uint8List> darkFace(WidgetTester tester) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      const int w = 540, h = 340;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(w.toDouble(), h.toDouble()),
            const [Color(0xFF0B2A4A), Color(0xFF123F6B)],
          ),
      );
      canvas.drawCircle(
        const Offset(440, 60),
        90,
        Paint()..color = const Color(0x33FFFFFF),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      bytes = data!.buffer.asUint8List();
    });
    return bytes;
  }

  AccountBrief brief(Uint8List face, int opacity) => AccountBrief(
        id: 1,
        journalId: 1,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 1234567,
        balance: 1234567,
        icon: '💳',
        color: null,
        active: true,
        note: '工资卡',
        cardFace: face,
        cardFaceOpacity: opacity,
      );

  Widget page(Uint8List face, int opacity) => Scaffold(
        backgroundColor: const Color(0xFFF4F6F8),
        appBar: AppBar(title: Text('卡面遮罩 $opacity%')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountBalanceCard(account: brief(face, opacity)),
              const SizedBox(height: 14),
              Text(
                '遮罩不透明度 $opacity%（0 = 图片原样，100 = 最浓）',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );

  Future<void> renderOpacity(WidgetTester tester, int opacity) async {
    final face = await darkFace(tester);
    final file = await renderToPng(
      tester,
      page(face, opacity),
      '$_outDir/p29_f6_opacity_$opacity.png',
      size: const Size(480, 380),
      dpr: 2,
      afterPump: () async {
        await tester.runAsync(() async {
          await precacheImage(
            MemoryImage(face),
            tester.element(find.byType(AccountBalanceCard)),
          );
        });
        await tester.pump();
      },
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  }

  testWidgets('渲染核验：遮罩 0%（不叠遮罩、图片原样）', (tester) async {
    await renderOpacity(tester, 0);
  });

  testWidgets('渲染核验：遮罩 50%', (tester) async {
    await renderOpacity(tester, 50);
  });

  testWidgets('渲染核验：遮罩 100%（最浓）', (tester) async {
    await renderOpacity(tester, 100);
  });
}
