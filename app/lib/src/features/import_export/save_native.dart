import 'dart:convert';

import 'package:file_picker/file_picker.dart';

/// 移动端 / 桌面：file_picker 保存对话框（12.x：直接传 bytes 保存）。
Future<String?> nativeSave(String filename, String content) async {
  final uri = await FilePicker.saveFile(
    dialogTitle: '导出',
    fileName: filename,
    bytes: utf8.encode(content),
  );
  if (uri == null) return null;
  return uri.toFilePath();
}