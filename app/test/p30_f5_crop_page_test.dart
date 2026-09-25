import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十期 F5 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p30_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

/// 捕获从裁剪页 pop 回来的结果 / 是否已 pop。
class _Holder {
  CardFaceCropResult? value;
  bool popped = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 生成一张待裁剪图（纯色或双向渐变），[w]/[h] 控制长宽比。
  Future<ui.Image> makeImage(
    WidgetTester tester, {
    int w = 800,
    int h = 400,
    Color color = const Color(0xFF1565C0),
    bool gradient = false,
  }) async {
    late ui.Image image;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      if (gradient) {
        canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(w.toDouble(), h.toDouble()),
              const [Color(0xFF0B2A4A), Color(0xFF3E5A9C)],
            ),
        );
      } else {
        canvas.drawRect(rect, Paint()..color = color);
      }
      final picture = recorder.endRecording();
      image = await picture.toImage(w, h);
      picture.dispose();
    });
    return image;
  }

  Future<_Holder> pushCrop(
    WidgetTester tester, {
    required ui.Image image,
    required Future<Uint8List> Function(ui.Image, Size, Matrix4) cropOverride,
    Uint8List? sourceBytes,
  }) async {
    final holder = _Holder();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            Navigator.of(context)
                .push<CardFaceCropResult>(MaterialPageRoute(
                  builder: (_) => CardFaceCropScreen(
                    sourceBytes: sourceBytes ?? Uint8List(0),
                    decodedOverride: image,
                    cropOverride: cropOverride,
                  ),
                ))
                .then((v) {
              holder.value = v;
              holder.popped = true;
            });
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return holder;
  }

  group('F5-1 一体化裁剪页结构（不滚动 + 描边 + 滑块）', () {
    testWidgets('页面不滚动、取景框有高对比描边、第 1 步带遮罩滑块', (tester) async {
      final image = await makeImage(tester);
      await tester.pumpWidget(MaterialApp(
        home: CardFaceCropScreen(
          sourceBytes: Uint8List(0),
          decodedOverride: image,
        ),
      ));
      await tester.pumpAndSettle();

      // 三十期 F5 / I12：不再有页面滚动视图（取景区固定）。
      expect(find.byType(ListView), findsNothing);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      // 三十期 F5 / I10：高对比描边。
      expect(find.byKey(cropFrameBorderKey), findsOneWidget);
      // 三十期 F5 / D8=A：第 1 步页内调遮罩。
      expect(find.byType(Slider), findsOneWidget);
      expect(find.textContaining('第 1/2 步'), findsOneWidget);
      image.dispose();
    });

    testWidgets('单指拖动只移动图片，页面不动', (tester) async {
      final image = await makeImage(tester, w: 800, h: 400);
      await tester.pumpWidget(MaterialApp(
        home: CardFaceCropScreen(
          sourceBytes: Uint8List(0),
          decodedOverride: image,
        ),
      ));
      await tester.pumpAndSettle();

      final before = tester.getTopLeft(find.byType(RawImage));
      await tester.drag(find.byType(InteractiveViewer), const Offset(60, 0));
      await tester.pumpAndSettle();
      final after = tester.getTopLeft(find.byType(RawImage));
      expect(after.dx, isNot(closeTo(before.dx, 0.5)),
          reason: '拖动应只移动图片（页面本身不滚动）');
      image.dispose();
    });

    testWidgets('第 2 步无遮罩滑块，「上一步」可回第 1 步', (tester) async {
      final image = await makeImage(tester);
      await pushCrop(
        tester,
        image: image,
        cropOverride: (s, f, t) async => Uint8List.fromList([1]),
      );
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(find.textContaining('第 2/2 步'), findsOneWidget);
      expect(find.byType(Slider), findsNothing, reason: '第 2 步不再显示遮罩');
      expect(find.byKey(cropFrameBorderKey), findsOneWidget);

      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      image.dispose();
    });
  });

  group('F5-2 遮罩页内设定随结果回传', () {
    testWidgets('拖遮罩到 0% → 完成，结果 cardFaceOpacity == 0', (tester) async {
      final image = await makeImage(tester);
      final holder = await pushCrop(
        tester,
        image: image,
        cropOverride: (s, f, t) async => Uint8List.fromList([1, 2, 3]),
      );
      await tester.drag(find.byType(Slider), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);

      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(holder.popped, isTrue);
      expect(holder.value!.cardFaceOpacity, 0);
      image.dispose();
    });
  });

  group('F5-3 渲染核验 PNG（中文可读）', () {
    Future<File> renderScreen(
      WidgetTester tester,
      ui.Image image,
      String name, {
      Size size = const Size(420, 760),
      Future<void> Function()? afterPump,
    }) =>
        renderToPng(
          tester,
          Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: CardFaceCropScreen(
              sourceBytes: Uint8List(0),
              decodedOverride: image,
              cropOverride: (s, f, t) async => Uint8List.fromList([1, 2, 3]),
            ),
          ),
          '$_outDir/$name',
          size: size,
          afterPump: afterPump,
        );

    testWidgets('白卡面取景框出图（高对比描边可辨）', (tester) async {
      final image = await makeImage(tester, color: Colors.white);
      final file = await renderScreen(tester, image, 'p30_f5_crop_white.png');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(find.byKey(cropFrameBorderKey), findsOneWidget);
      image.dispose();
    });

    testWidgets('普通卡面取景框出图', (tester) async {
      final image = await makeImage(tester, gradient: true);
      final file = await renderScreen(tester, image, 'p30_f5_crop_normal.png');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      image.dispose();
    });

    testWidgets('第 2 步（4:1 横条）界面出图', (tester) async {
      final image = await makeImage(tester, gradient: true);
      final file = await renderScreen(
        tester,
        image,
        'p30_f5_crop_step2_strip.png',
        afterPump: () async {
          await tester.tap(find.text('下一步'));
          await tester.pumpAndSettle();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      image.dispose();
    });

    testWidgets('遮罩滑块实时预览出图（拉满 100%）', (tester) async {
      final image = await makeImage(tester, gradient: true);
      final file = await renderScreen(
        tester,
        image,
        'p30_f5_crop_mask_preview.png',
        afterPump: () async {
          await tester.drag(find.byType(Slider), const Offset(2000, 0));
          await tester.pumpAndSettle();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 100.0);
      image.dispose();
    });
  });
}
