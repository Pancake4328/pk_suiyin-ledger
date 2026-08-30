import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'save_native_stub.dart' if (dart.library.io) 'save_native.dart';
import 'web_download_stub.dart' if (dart.library.html) 'web_download.dart';

/// 导出保存入口：Web 触发浏览器下载，移动端/桌面弹出保存对话框。
/// 返回保存路径（移动端）；Web 或用户取消时返回 null。
Future<String?> saveToFile(
  BuildContext context,
  String filename,
  String content,
) async {
  if (kIsWeb) {
    webDownload(filename, content);
    return null;
  }
  return nativeSave(filename, content);
}