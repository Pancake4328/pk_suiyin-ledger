import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../../data/database.dart';
import '../transactions/attachment_io.dart'
    if (dart.library.html) '../transactions/attachment_io_stub.dart';
import 'export_service.dart';

/// ZIP 备份服务。备份 = `backup.zip`（data.json = exportJson 全量数据 + attachments/ 附件文件）。
class BackupService {
  BackupService(this.db);

  final AppDatabase db;

  static const String _dataJsonName = 'data.json';
  static const String _attachmentsPrefix = 'attachments/';

  /// 导出 ZIP 备份。
  Future<Uint8List> exportBackup() async {
    final service = ExportService(db);
    final json = await service.exportJson();
    final jsonBytes = Uint8List.fromList(utf8.encode(json));

    final archive = Archive();
    archive.addFile(ArchiveFile(_dataJsonName, jsonBytes.length, jsonBytes));

    final attachments = await db.select(db.attachments).get();
    for (final a in attachments) {
      final name = _basename(a.localPath ?? a.filename);
      final bytes = await _readAttachmentBytes(a);
      if (bytes == null) continue;
      archive.addFile(
          ArchiveFile('$_attachmentsPrefix$name', bytes.length, bytes));
    }

    final encodedOutput = ZipEncoder().encode(archive);
    final encoded = encodedOutput ?? const <int>[];
    return encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
  }

  /// 读取附件字节：Web 取 blob 列；非 Web 读 localPath 文件（缺失跳过）。
  Future<Uint8List?> _readAttachmentBytes(Attachment a) async {
    if (kIsWeb) return a.data;
    final path = a.localPath;
    if (path == null) return null;
    try {
      return await readAttachmentFile(path);
    } catch (_) {
      return null;
    }
  }

  /// 防穿越：仅取路径最后一段作为文件名。
  static String _basename(String path) {
    final segments = path.split(RegExp(r'[/\\]'));
    return segments.isNotEmpty ? segments.last : path;
  }
}