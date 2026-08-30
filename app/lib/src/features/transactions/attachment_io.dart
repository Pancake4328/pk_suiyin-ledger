import 'dart:io' as io;
import 'dart:typed_data';

/// 移动端/桌面：写入附件文件（应用私有目录下）。
Future<void> writeAttachmentFile(String path, Uint8List bytes) async {
  final file = io.File(path);
  await file.create(recursive: true);
  await file.writeAsBytes(bytes);
}

/// 读取附件文件字节。
Future<Uint8List> readAttachmentFile(String path) async {
  return io.File(path).readAsBytes();
}

/// 删除附件文件（不存在时静默）。
Future<void> deleteAttachmentFile(String path) async {
  final f = io.File(path);
  if (await f.exists()) await f.delete();
}