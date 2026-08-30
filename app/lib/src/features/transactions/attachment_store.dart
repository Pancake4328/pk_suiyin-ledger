import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../../data/database.dart';
import 'attachment_io.dart'
    if (dart.library.html) 'attachment_io_stub.dart';

class AttachmentData {
  const AttachmentData({
    this.id = '',
    this.txId,
    this.path = '',
    required this.name,
    required this.size,
    this.type,
    this.data,
    this.rejectedReason,
  });

  final String id;
  final int? txId;
  final String path;
  final String name;
  final int size;
  final String? type;
  final Uint8List? data;
  final String? rejectedReason;

  bool get isRejected => rejectedReason != null;
}

class AttachmentStore {
  AttachmentStore(this._db);

  final AppDatabase _db;

  static const int maxBytes = 10 * 1024 * 1024;
  static const String maxBytesMessage = '单个文件不能超过 10MB';

  /// 多选图片：校验 ≤10MB（超限跳过并记录原因）→ 保存。
  /// 移动端/桌面写应用私有目录 attachments/；Web 字节存数据库 blob 列。
  Future<List<AttachmentData>> pickAndSave(List<PlatformFile> files) async {
    if (files.isEmpty) return const [];
    final results = <AttachmentData>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      if (bytes == null) {
        results.add(AttachmentData(
          name: file.name,
          size: file.size,
          type: _inferMime(file.name),
          rejectedReason: '无法读取文件',
        ));
        continue;
      }
      results.add(await saveBytes(
        name: file.name,
        bytes: bytes,
        type: _inferMime(file.name),
      ));
    }
    return results;
  }

  /// 校验并保存单个附件；超限返回带 rejectedReason 的结果。
  Future<AttachmentData> saveBytes({
    required String name,
    required Uint8List bytes,
    String? type,
  }) async {
    if (bytes.length > maxBytes) {
      return AttachmentData(
        name: name,
        size: bytes.length,
        type: type ?? _inferMime(name),
        rejectedReason: maxBytesMessage,
      );
    }
    final mime = type ?? _inferMime(name);
    if (kIsWeb) {
      final id = await _db.into(_db.attachments).insert(
            AttachmentsCompanion.insert(
              filename: name,
              mime: mime,
              localPath: const Value.absent(),
              webBlobKey: Value('web://$name'),
              size: Value(bytes.length),
              data: Value(bytes),
            ),
          );
      return AttachmentData(
        id: '$id',
        name: name,
        size: bytes.length,
        type: mime,
        path: 'web://$id',
        data: bytes,
      );
    }
    final docDir = await privateDocumentsPath;
    final path =
        '$docDir/attachments/${DateTime.now().millisecondsSinceEpoch}_$name';
    await writeAttachmentFile(path, bytes);
    final id = await _db.into(_db.attachments).insert(
          AttachmentsCompanion.insert(
            filename: name,
            mime: mime,
            localPath: Value(path),
            webBlobKey: const Value.absent(),
            size: Value(bytes.length),
          ),
        );
    return AttachmentData(
      id: '$id',
      name: name,
      size: bytes.length,
      type: mime,
      path: path,
    );
  }

  /// 提交流水后把已保存附件与该流水关联。
  Future<void> attachToTx(int txId, List<String> ids) async {
    for (final id in ids) {
      final intId = int.tryParse(id);
      if (intId == null) continue;
      await (_db.update(_db.attachments)..where((t) => t.id.equals(intId)))
          .write(AttachmentsCompanion(txId: Value(txId)));
    }
  }

  /// 读取某流水全部附件。Web 用 data（blob），非 Web 用 localPath。
  Future<List<AttachmentData>> listForTx(int txId) async {
    final rows = await (_db.select(_db.attachments)
          ..where((t) => t.txId.equals(txId)))
        .get();
    return rows.map(_rowToData).toList();
  }

  /// 删除附件：非 Web 同时删除磁盘文件；Web 删除库行即移除 blob。
  Future<void> delete(String id) async {
    final intId = int.tryParse(id);
    if (intId == null) return;
    final row = await (_db.select(_db.attachments)
          ..where((t) => t.id.equals(intId)))
        .getSingleOrNull();
    if (row == null) return;
    if (!kIsWeb && row.localPath != null) {
      await deleteAttachmentFile(row.localPath!);
    }
    await (_db.delete(_db.attachments)..where((t) => t.id.equals(intId))).go();
  }

  /// 读取附件字节用于展示（非 Web 从文件读，Web 直接取 blob）。
  Future<Uint8List?> readBytes(AttachmentData data) async {
    if (kIsWeb) return data.data;
    if (data.path.isEmpty) return null;
    return readAttachmentFile(data.path);
  }

  AttachmentData _rowToData(Attachment row) {
    if (kIsWeb) {
      return AttachmentData(
        id: '${row.id}',
        txId: row.txId,
        path: 'web://${row.id}',
        name: row.filename,
        size: row.size,
        type: row.mime,
        data: row.data,
      );
    }
    return AttachmentData(
      id: '${row.id}',
      txId: row.txId,
      path: row.localPath ?? '',
      name: row.filename,
      size: row.size,
      type: row.mime,
    );
  }

  String _inferMime(String name) {
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 ? name.substring(dot).toLowerCase() : '';
    return switch (ext) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.gif' => 'image/gif',
      '.webp' => 'image/webp',
      '.bmp' => 'image/bmp',
      '.heic' => 'image/heic',
      _ => 'application/octet-stream',
    };
  }
}