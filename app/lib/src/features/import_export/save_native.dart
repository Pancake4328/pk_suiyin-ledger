import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// 移动端 / 桌面：file_picker 保存对话框，UTF-8 写盘。
Future<String?> nativeSave(String filename, String content) async {
  final uri = await FilePicker.saveFile(
    dialogTitle: '导出',
    fileName: filename,
  );
  if (uri == null) return null;
  await File(uri.toFilePath()).writeAsString(content, encoding: utf8);
  return uri.toFilePath();
}