import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';
import '../transactions/attachment_io.dart'
    if (dart.library.html) '../transactions/attachment_io_stub.dart';
import 'export_service.dart';

/// 备份/恢复结果。warnings 为不影响数据完整性的提示（如版本不匹配）。
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.transactions,
    required this.attachments,
    this.warnings = const [],
  });

  final int transactions;
  final int attachments;
  final List<String> warnings;
}

/// ZIP 备份/恢复服务。
/// 备份 = `backup.zip`（`data.json` = exportJson 全量数据 + `attachments/` 附件文件）。
/// 恢复 = 解压 → 校验 → 清库重灌 → 附件还原（仅取文件名 basename，防路径穿越）。
class BackupService {
  BackupService(this.db, {Future<String> Function()? dirProvider})
      : _dirProvider = dirProvider ?? _defaultDir;

  final AppDatabase db;
  final Future<String> Function() _dirProvider;

  static const String _dataJsonName = 'data.json';
  static const String _attachmentsPrefix = 'attachments/';

  static Future<String> _defaultDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}/attachments';
  }

  /// 导出 ZIP 备份。
  ///
  /// 三十九期 F4：[onProgress] 分阶段上报（导出数据 → 打包附件 N/M → 压缩），
  /// 便于 UI 显示进度条与预计剩余时间。
  Future<Uint8List> exportBackup({
    void Function(int processed, int total, String stage)? onProgress,
  }) async {
    onProgress?.call(0, 1, '导出数据');
    final service = ExportService(db);
    final json = await service.exportJson();
    final jsonBytes = Uint8List.fromList(utf8.encode(json));
    onProgress?.call(1, 1, '导出数据');

    final archive = Archive();
    archive.addFile(ArchiveFile(_dataJsonName, jsonBytes.length, jsonBytes));

    final attachments = await db.select(db.attachments).get();
    // 即使没有附件也上报该阶段（否则 UI 会跳过"打包附件"这一步）
    onProgress?.call(0, attachments.length, '打包附件');
    for (var i = 0; i < attachments.length; i++) {
      final a = attachments[i];
      final name = _basename(a.localPath ?? a.filename);
      final bytes = await _readAttachmentBytes(a);
      if (bytes != null) {
        archive.addFile(
            ArchiveFile('$_attachmentsPrefix$name', bytes.length, bytes));
      }
      onProgress?.call(i + 1, attachments.length, '打包附件');
    }
    if (attachments.isEmpty) {
      onProgress?.call(1, 1, '打包附件');
    }

    onProgress?.call(0, 1, '压缩备份');
    final encodedOutput = ZipEncoder().encode(archive);
    final encoded = encodedOutput ?? const <int>[];
    onProgress?.call(1, 1, '压缩备份');
    return encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
  }

  /// 恢复备份：清库重灌 + 附件还原。
  ///
  /// 三十九期 F4：[onProgress] 分阶段上报（解压 → 逐表恢复 i/N → 重算余额 → 附件）。
  Future<BackupRestoreResult> restoreBackup(
    Uint8List bytes, {
    void Function(int processed, int total, String stage)? onProgress,
  }) async {
    onProgress?.call(0, 1, '解压备份');
    final warnings = <String>[];
    final archive = ZipDecoder().decodeBytes(bytes);
    if (archive.files.isEmpty) throw StateError('备份文件不是有效的 ZIP');

    final dataFile = _findFile(archive, _dataJsonName);
    if (dataFile == null) throw StateError('备份文件缺少 data.json');

    final map =
        jsonDecode(utf8.decode(_contentBytes(dataFile))) as Map<String, dynamic>;
    final version = map['version'];
    if (version != 1) {
      warnings.add('备份数据版本 $version，当前支持 version 1，已按默认规则导入');
    }
    final data = (map['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};

    onProgress?.call(1, 1, '解压备份');
    await _clearAll();

    const tableSteps = 8;
    var step = 0;
    void tableDone(String name) {
      step++;
      onProgress?.call(step, tableSteps, '恢复 $name');
    }

    await _restoreUsers(data['users'] as List?);
    tableDone('用户');
    await _restoreJournals(data['journals'] as List?);
    tableDone('账本');
    await _restoreJournalMembers(data['journalMembers'] as List?);
    tableDone('账本成员');
    await _restoreAccounts(data['accounts'] as List?);
    tableDone('账户');
    await _restoreCategories(data['categories'] as List?);
    tableDone('分类');
    await _restoreTags(data['tags'] as List?);
    tableDone('标签');
    final txCount = await _restoreTransactions(data['transactions'] as List?);
    tableDone('流水');
    await _restoreTxTags(data['txTags'] as List?);
    tableDone('流水标签');

    // 二十期：恢复后重建逐笔余额（balance_after）
    final accounts = await db.select(db.accounts).get();
    for (var i = 0; i < accounts.length; i++) {
      await recalcAccountBalances(db, accounts[i].id);
      onProgress?.call(i + 1, accounts.length, '重算余额');
    }

    final attCount = await _restoreAttachments(
      archive,
      data['attachments'] as List?,
      onProgress: onProgress,
    );

    return BackupRestoreResult(
      transactions: txCount,
      attachments: attCount,
      warnings: warnings,
    );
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

  /// 还原附件：zip 内附件文件仅取 basename 写回，未命中时降级为库记录。
  Future<int> _restoreAttachments(
    Archive archive,
    List? rows, {
    void Function(int processed, int total, String stage)? onProgress,
  }) async {
    final zipFiles = <String, ArchiveFile>{};
    for (final f in archive.files) {
      if (f.name.startsWith(_attachmentsPrefix)) {
        zipFiles[f.name.substring(_attachmentsPrefix.length)] = f;
      }
    }

    var count = 0;
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      final id = r['id'] as int;
      final filename = r['filename'] as String;
      final zipName = _basename(r['localPath'] as String? ?? filename);
      final entry = zipFiles[zipName];
      Uint8List? fileBytes;
      if (entry != null) {
        try {
          fileBytes = _contentBytes(entry);
        } catch (_) {
          fileBytes = null;
        }
      }

      if (kIsWeb) {
        await db.into(db.attachments).insert(AttachmentsCompanion(
              id: Value(id),
              txId: Value(r['txId'] as int?),
              filename: Value(filename),
              mime: Value(r['mime'] as String? ?? ''),
              localPath: const Value.absent(),
              webBlobKey:
                  Value(r['webBlobKey'] as String? ?? 'web://$filename'),
              size: Value(fileBytes?.length ?? r['size'] as int? ?? 0),
              data: Value(fileBytes),
            ));
      } else {
        String? localPath;
        if (fileBytes != null) {
          final dir = await _dirProvider();
          localPath = '$dir/$zipName';
          try {
            await writeAttachmentFile(localPath, fileBytes);
          } catch (_) {
            localPath = null;
          }
        }
        await db.into(db.attachments).insert(AttachmentsCompanion(
              id: Value(id),
              txId: Value(r['txId'] as int?),
              filename: Value(filename),
              mime: Value(r['mime'] as String? ?? ''),
              localPath: Value(localPath),
              webBlobKey: Value(r['webBlobKey'] as String?),
              size: Value(fileBytes?.length ?? r['size'] as int? ?? 0),
              data: const Value.absent(),
            ));
      }
      count++;
    }
    return count;
  }

  Future<void> _restoreUsers(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.users).insert(UsersCompanion(
            id: Value(r['id'] as int),
            username: Value(r['username'] as String),
            passwordEnc: Value(r['passwordEnc'] as String),
            cloudId: Value(r['cloudId'] as String?),
            createdAt: Value(_dt(r['createdAt'])),
          ));
    }
  }

  Future<void> _restoreJournals(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.journals).insert(JournalsCompanion(
            id: Value(r['id'] as int),
            ownerUserId: Value(r['ownerUserId'] as int),
            name: Value(r['name'] as String),
            icon: Value(r['icon'] as String? ?? '📒'),
            color: Value(r['color'] as String?),
            note: Value(r['note'] as String?),
            isDefault: Value(r['isDefault'] as bool? ?? false),
            budgetEnabled: Value(r['budgetEnabled'] as bool? ?? true),
            createdAt: Value(_dt(r['createdAt'])),
          ));
    }
  }

  Future<void> _restoreJournalMembers(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.journalMembers).insert(JournalMembersCompanion(
            id: Value(r['id'] as int),
            journalId: Value(r['journalId'] as int),
            userId: Value(r['userId'] as int),
            role: Value(r['role'] as String? ?? 'member'),
          ));
    }
  }

  Future<void> _restoreAccounts(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.accounts).insert(AccountsCompanion(
            id: Value(r['id'] as int),
            journalId: Value(r['journalId'] as int),
            name: Value(r['name'] as String),
            type: Value(r['type'] as String? ?? 'cash'),
            initialBalance: Value(r['initialBalance'] as int? ?? 0),
            balance: Value(r['balance'] as int? ?? 0),
            icon: Value(r['icon'] as String? ?? '💳'),
            color: Value(r['color'] as String?),
            active: Value(r['active'] as bool? ?? true),
            note: Value(r['note'] as String?),
            cardNoEnc: Value(r['cardNoEnc'] as String?),
            cardFace: Value(r['cardFace'] == null
                ? null
                : base64Decode(r['cardFace'] as String)),
            cardFaceOpacity: Value(r['cardFaceOpacity'] as int?),
            cardFaceStrip: Value(r['cardFaceStrip'] == null
                ? null
                : base64Decode(r['cardFaceStrip'] as String)),
          ));
    }
  }

  Future<void> _restoreCategories(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.categories).insert(CategoriesCompanion(
            id: Value(r['id'] as int),
            journalId: Value(r['journalId'] as int),
            parentId: Value(r['parentId'] as int?),
            name: Value(r['name'] as String),
            icon: Value(r['icon'] as String? ?? '🏷️'),
            sort: Value(r['sort'] as int? ?? 0),
            type: Value(r['type'] as String? ?? 'expense'),
          ));
    }
  }

  Future<void> _restoreTags(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.tags).insert(TagsCompanion(
            id: Value(r['id'] as int),
            name: Value(r['name'] as String),
            color: Value(r['color'] as String?),
          ));
    }
  }

  Future<int> _restoreTransactions(List? rows) async {
    var count = 0;
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.transactions).insert(TransactionsCompanion(
            id: Value(r['id'] as int),
            journalId: Value(r['journalId'] as int),
            accountId: Value(r['accountId'] as int),
            type: Value(r['type'] as String),
            amount: Value(r['amount'] as int),
            categoryId: Value(r['categoryId'] as int?),
            datetime: Value(_dt(r['datetime'])),
            note: Value(r['note'] as String? ?? ''),
            transferPairId: Value(r['transferPairId'] as int?),
            recurrence: Value(r['recurrence'] as String?),
            createdAt: Value(_dt(r['createdAt'])),
            updatedAt: Value(_dt(r['updatedAt'])),
            version: Value(r['version'] as int? ?? 1),
          ));
      count++;
    }
    return count;
  }

  Future<void> _restoreTxTags(List? rows) async {
    for (final r in (rows ?? const []).cast<Map<String, dynamic>>()) {
      await db.into(db.txTags).insert(TxTagsCompanion(
            id: Value(r['id'] as int),
            txId: Value(r['txId'] as int),
            tagId: Value(r['tagId'] as int),
          ));
    }
  }

  /// 清空全部表数据（顺序按 FK 依赖：先删子表再删父表）。
  Future<void> _clearAll() async {
    await db.delete(db.txTags).go();
    await db.delete(db.attachments).go();
    await db.delete(db.transactions).go();
    await db.delete(db.goals).go();
    await db.delete(db.budgets).go();
    await db.delete(db.journalMembers).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.tags).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
  }

  DateTime _dt(Object? value) {
    return DateTime.parse(value as String);
  }

  static ArchiveFile? _findFile(Archive archive, String name) {
    for (final f in archive.files) {
      if (f.name == name) return f;
    }
    return null;
  }

  /// 防穿越：仅取路径最后一段作为文件名。
  static String _basename(String path) {
    final segments = path.split(RegExp(r'[/\\\\]'));
    return segments.isNotEmpty ? segments.last : path;
  }

  /// 读取压缩包内条目的字节内容。
  static Uint8List _contentBytes(ArchiveFile file) {
    final content = file.content;
    if (content is Uint8List) return content;
    if (content is List<int>) return Uint8List.fromList(content);
    throw StateError('备份条目不可读：${file.name}');
  }
}