import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';

import 'support/render_helper.dart';

/// 二十九期 F3：账户卡面渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p29_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AccountBrief brief({Uint8List? face}) => AccountBrief(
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
      );

  Widget page(Uint8List? face) => Scaffold(
        backgroundColor: const Color(0xFFF4F6F8),
        appBar: AppBar(title: const Text('账户详情')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountBalanceCard(account: brief(face: face)),
              const SizedBox(height: 16),
              const Text(
                'F3 卡面核验：1.45 展示比例；卡面无账户名；余额放大；'
                '备注保留。',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );

  /// 生成一张深蓝渐变卡面（深色 → 遮罩走深色分支，白字可读）。
  Future<Uint8List> darkCardFace(WidgetTester tester) async {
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

  testWidgets('第 0 步自证：渲染辅助加载 Material 图标字体，图标不再是方框',
      (tester) async {
    final file = await renderToPng(
      tester,
      Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Wrap(
                spacing: 24,
                children: [
                  Icon(Icons.restaurant, size: 44, color: Color(0xFF3E9C6D)),
                  Icon(Icons.local_cafe, size: 44, color: Color(0xFF8D6E63)),
                  Icon(Icons.search, size: 44, color: Color(0xFF3E5A9C)),
                ],
              ),
              SizedBox(height: 12),
              Text('图标字体自证', style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      ),
      '$_outDir/p29_f3_render_helper_icons.png',
      size: const Size(320, 140),
    );

    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });

  testWidgets('渲染核验：无卡面（1.45 比例 + 去账户名 + 余额放大 + 备注）',
      (tester) async {
    final file = await renderToPng(
      tester,
      page(null),
      '$_outDir/p29_f3_card_without_face.png',
      size: const Size(480, 380),
      dpr: 2,
    );

    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：有卡面（1.45 比例 + 叠层余额可读 + 无账户名）',
      (tester) async {
    final face = await darkCardFace(tester);

    final file = await renderToPng(
      tester,
      page(face),
      '$_outDir/p29_f3_card_with_face.png',
      size: const Size(480, 380),
      dpr: 2,
      afterPump: () async {
        // 让内存图片完成解码，确保截图中卡面真实可见。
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
  });
}
