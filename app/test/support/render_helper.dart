import 'dart:io';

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
