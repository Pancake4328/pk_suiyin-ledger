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

/// 拉丁/数字字体（纯 TTF）。
///
/// 注意：[cjkFontPath] 是「回退字体」，只含 CJK 字形，不含拉丁字母、数字、
/// 标点等；若只把 `fontFamily` 设为 [cjkFontFamily]，`¥328.00` 这类内容会因
/// 缺字渲染成方框。故再加载一款拉丁字体作为 `fontFamilyFallback`。
const String latinFontPath =
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';

/// 通过 [loadLatinFont] 注册到引擎的字体 family 名。
const String latinFontFamily = 'Latin';

bool _cjkFontLoaded = false;
bool _latinFontLoaded = false;

/// 用 [FontLoader] 把 [cjkFontPath] 注册为 [cjkFontFamily]。
///
/// 幂等：重复调用只加载一次。字体文件缺失时抛 [StateError]。
Future<void> loadChineseFont() async {
  if (_cjkFontLoaded) return;
  await _loadFont(cjkFontFamily, cjkFontPath);
  _cjkFontLoaded = true;
}

/// 用 [FontLoader] 把 [latinFontPath] 注册为 [latinFontFamily]。
///
/// 主要作为中文渲染时数字/拉丁字符的回退字体，通常在 [loadChineseFont] 之后。
Future<void> loadLatinFont() async {
  if (_latinFontLoaded) return;
  await _loadFont(latinFontFamily, latinFontPath);
  _latinFontLoaded = true;
}

/// 同步读取字体文件并注册到引擎。
///
/// 必须同步读取：`testWidgets` 主体运行在 `FakeAsync` 区，真实的异步
/// `dart:io` 操作不会回调，`await file.readAsBytes()` 会永久挂起。
Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError('未找到系统字体：$path');
  }
  final bytes = file.readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// 离屏渲染 [widget] 并把 PNG 写到 [outPath]，返回该文件。
///
/// - 会先加载中文字体与拉丁回退字体，并把 [cjkFontFamily] 设为 [MaterialApp]
///   主题默认字体（[latinFontFamily] 作 fallback），保证中文与数字都可读。
/// - [size] 为逻辑尺寸，[dpr] 为像素密度；二者决定输出像素大小。
/// - [outPath] 所在目录不存在时自动创建。
Future<File> renderToPng(
  WidgetTester tester,
  Widget widget,
  String outPath, {
  Size size = const Size(480, 320),
  double dpr = 1.0,
  Future<void> Function()? afterPump,
}) async {
  await loadChineseFont();
  await loadLatinFont();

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
          theme: ThemeData(
            fontFamily: cjkFontFamily,
            fontFamilyFallback: const [latinFontFamily],
          ),
          home: widget,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 可选：首帧后允许测试预加载资源（如内存图片）再截图。
    if (afterPump != null) await afterPump();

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

  // 同步写入：同上，testWidgets 主体下真实异步 IO 不回调。
  final file = File(outPath);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}
