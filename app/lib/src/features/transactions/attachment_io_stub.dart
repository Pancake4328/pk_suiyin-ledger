import 'dart:typed_data';

/// Web 平台：附件数据存数据库 blob 列，本组函数不适用（保持签名兼容）。
Future<void> writeAttachmentFile(String path, Uint8List bytes) async {
  throw UnsupportedError('Web: 附件数据存 blob 列，不使用文件 IO');
}

Future<Uint8List> readAttachmentFile(String path) async {
  throw UnsupportedError('Web: 附件数据存 blob 列，不使用文件 IO');
}

Future<void> deleteAttachmentFile(String path) async {}