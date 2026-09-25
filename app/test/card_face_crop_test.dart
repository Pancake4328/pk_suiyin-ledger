import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart'
    show cardFaceAspectRatio;
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';

/// 二十八期 F2：自研裁剪——坐标换算 / 输出尺寸比例 / 无黑边 + 裁剪页交互。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 生成一张「左红右蓝」的测试图（横向可分辨，便于验证裁向与无变形）。
  Future<ui.Image> makeImage(WidgetTester tester,
      {int w = 400, int h = 400}) async {
    late ui.Image image;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w / 2, h.toDouble()),
        Paint()..color = const Color(0xFFFF0000),
      );
      canvas.drawRect(
        Rect.fromLTWH(w / 2, 0, w / 2, h.toDouble()),
        Paint()..color = const Color(0xFF0000FF),
      );
      final picture = recorder.endRecording();
      image = await picture.toImage(w, h);
      picture.dispose();
    });
    return image;
  }

  Future<List<int>> pixelAt(
      WidgetTester tester, ui.Image image, int x, int y) async {
    late List<int> rgba;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final px = data!.buffer.asUint8List();
      final i = (y * image.width + x) * 4;
      rgba = [px[i], px[i + 1], px[i + 2], px[i + 3]];
    });
    return rgba;
  }

  testWidgets('cropViewportToPng：输出 680 高、卡面统一比例、无黑边、左右方向正确',
      (tester) async {
    final source = await makeImage(tester, w: 400, h: 400);
    final frame = Size(400, 400 / cardFaceAspectRatio);

    late Uint8List out;
    await tester.runAsync(() async {
      out = await cropViewportToPng(
        source: source,
        frameSize: frame,
        transform: Matrix4.identity(),
      );
    });

    late ui.Image decoded;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(out);
      decoded = (await codec.getNextFrame()).image;
      codec.dispose();
    });

    expect(decoded.height, cardFaceOutputHeight);
    expect(decoded.width / decoded.height, closeTo(cardFaceAspectRatio, 0.01));
    expect(
      decoded.width,
      (cardFaceOutputHeight * cardFaceAspectRatio).round(),
    );

    // 无变形：左半红、右半蓝（仅等比/平移，不旋转不拉伸）。
    final left = await pixelAt(tester, decoded, 5, decoded.height ~/ 2);
    final right = await pixelAt(
        tester, decoded, decoded.width - 5, decoded.height ~/ 2);
    expect(left[0], greaterThan(200), reason: '左侧应偏红');
    expect(left[2], lessThan(60));
    expect(right[2], greaterThan(200), reason: '右侧应偏蓝');
    expect(right[0], lessThan(60));

    // 无黑边：四角不透明且非纯黑。
    for (final corner in [
      await pixelAt(tester, decoded, 1, 1),
      await pixelAt(tester, decoded, decoded.width - 2, 1),
      await pixelAt(tester, decoded, 1, decoded.height - 2),
      await pixelAt(tester, decoded, decoded.width - 2, decoded.height - 2),
    ]) {
      expect(corner[3], 255, reason: '不应有透明边');
      expect(corner[0] + corner[1] + corner[2], greaterThan(0),
          reason: '不应有黑边');
    }

    decoded.dispose();
    source.dispose();
  });

  testWidgets('cropViewportToPng：4:1 列表行横条输出（800×200，F8/D12）', (tester) async {
    final source = await makeImage(tester, w: 800, h: 800);
    final frame = Size(800, 800 / cardFaceStripAspectRatio);

    late Uint8List out;
    await tester.runAsync(() async {
      out = await cropViewportToPng(
        source: source,
        frameSize: frame,
        transform: Matrix4.identity(),
        outHeight: cardFaceStripOutputHeight,
        aspectRatio: cardFaceStripAspectRatio,
      );
    });

    late ui.Image decoded;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(out);
      decoded = (await codec.getNextFrame()).image;
      codec.dispose();
    });

    expect(decoded.height, cardFaceStripOutputHeight);
    expect(
      decoded.width,
      (cardFaceStripOutputHeight * cardFaceStripAspectRatio).round(),
    );
    expect(decoded.width / decoded.height, closeTo(4.0, 0.01));

    decoded.dispose();
    source.dispose();
  });

  Future<ParentBytes?> pushCropAndTap(
    WidgetTester tester, {
    required ui.Image image,
    required String button,
    Future<Uint8List> Function(ui.Image, Size, Matrix4)? cropOverride,
  }) async {
    ParentBytes? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            Navigator.of(context)
                .push<Uint8List>(MaterialPageRoute(
                  builder: (_) => CardFaceCropScreen(
                    sourceBytes: Uint8List(0),
                    decodedOverride: image,
                    cropOverride: cropOverride,
                  ),
                ))
                .then((v) => result = ParentBytes(v));
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('裁剪卡面'), findsOneWidget);
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('裁剪页：取消返回 null（调用方据此不改动）', (tester) async {
    final image = await makeImage(tester);
    final result = await pushCropAndTap(tester, image: image, button: '取消');
    expect(result, isNotNull);
    expect(result!.bytes, isNull);
    image.dispose();
  });

  testWidgets('裁剪页：确认返回裁剪字节', (tester) async {
    final image = await makeImage(tester);
    final expected = Uint8List.fromList([1, 2, 3, 4]);
    final result = await pushCropAndTap(
      tester,
      image: image,
      button: '确认',
      cropOverride: (source, frame, transform) async => expected,
    );
    expect(result, isNotNull);
    expect(result!.bytes, expected);
    image.dispose();
  });
}

/// 包一层以区分「返回 null 结果」与「未返回」。
class ParentBytes {
  const ParentBytes(this.bytes);
  final Uint8List? bytes;
}
