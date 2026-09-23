import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 系统中文字体（纯 TTF，含完整 CJK 字形）。
///
/// 测试环境默认字体不含 CJK，中文会渲染成方框；加载该字体后配合
/// `ThemeData(fontFamily: cjkFontFamily)` 即可让预览图中文可读。
const String cjkFontPath =
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf';

/// 通过 [loadChineseFont] 注册到引擎的字体 family 名。
const String cjkFontFamily = 'CJK';

bool _cjkFontLoaded = false;

/// 用 [FontLoader] 把 [cjkFontPath] 注册为 [cjkFontFamily]。
///
/// 幂等：重复调用只加载一次。字体文件缺失时抛 [StateError]。
Future<void> loadChineseFont() async {
  if (_cjkFontLoaded) return;
  final file = File(cjkFontPath);
  if (!file.existsSync()) {
    throw StateError('未找到系统中文字体：$cjkFontPath');
  }
  final bytes = await file.readAsBytes();
  final loader = FontLoader(cjkFontFamily)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
  _cjkFontLoaded = true;
}

/// 离屏渲染 [widget] 并把 PNG 写到 [outPath]，返回该文件。
///
/// - 会先调用 [loadChineseFont]，并把 [cjkFontFamily] 设为 [MaterialApp]
///   主题默认字体，保证中文可读（否则仍渲染成方框）。
/// - [size] 为逻辑尺寸，[dpr] 为像素密度；二者决定输出像素大小。
/// - [outPath] 所在目录不存在时自动创建。
Future<File> renderToPng(
  WidgetTester tester,
  Widget widget,
  String outPath, {
  Size size = const Size(480, 320),
  double dpr = 1.0,
}) async {
  await loadChineseFont();

  final previousSize = tester.view.physicalSize;
  final previousDpr = tester.view.devicePixelRatio;
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;

  late Uint8List bytes;
  try {
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: cjkFontFamily),
          home: widget,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final boundary = boundaryKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: dpr);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      bytes = data!.buffer.asUint8List();
      image.dispose();
    });
  } finally {
    tester.view.physicalSize = previousSize;
    tester.view.devicePixelRatio = previousDpr;
  }

  final file = File(outPath);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
  return file;
}
