import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'support/render_helper.dart';

/// 二十八期 F2 离屏渲染核验：账户详情余额卡「有卡面 / 无卡面」两种状态。
///
/// PNG 输出到 `/home/pancake/p28_render/`（**不写 /tmp**），中文可读，供人工看图确认。
const String _outDir = '/home/pancake/p28_render';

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
        backgroundColor: const Color(0xFFF5F6F8),
        appBar: AppBar(title: const Text('账户详情')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccountBalanceCard(account: brief(face: face)),
              const SizedBox(height: 16),
              const Text(
                '卡面核验：有卡面时应为深蓝卡面 + 白色可读文字；'
                '无卡面时应为默认浅色卡片。',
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
      // 右上角一块亮色装饰，模拟真实卡面图案。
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

  testWidgets('渲染核验：有卡面（银行卡比例 + 叠层文字可读）', (tester) async {
    Directory(_outDir).createSync(recursive: true);
    final face = await darkCardFace(tester);

    final file = await renderToPng(
      tester,
      page(face),
      '$_outDir/01_card_with_face.png',
      size: const Size(480, 400),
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

  testWidgets('渲染核验：无卡面（保持默认浅色样式）', (tester) async {
    Directory(_outDir).createSync(recursive: true);

    final file = await renderToPng(
      tester,
      page(null),
      '$_outDir/02_card_without_face.png',
      size: const Size(480, 400),
      dpr: 2,
    );

    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  });
}
