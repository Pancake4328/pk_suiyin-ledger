import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database.dart';
import '../import_export/backup_service.dart';
import '../transactions/attachment_io.dart'
    if (dart.library.html) '../transactions/attachment_io_stub.dart';

/// 一键清除：删除全部数据（表清空 + 附件文件），并重置偏好。
class WipeService {
  WipeService(this.db);
  final AppDatabase db;

  /// 清空全部表（按外键依赖顺序），并删除附件磁盘文件。
  Future<void> wipeAll() async {
    final attachments = await (db.select(db.attachments)).get();
    for (final att in attachments) {
      if (att.localPath != null) {
        try {
          await deleteAttachmentFile(att.localPath!);
        } catch (_) {}
      }
    }
    await _deleteAllTables();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auto_backup');
  }

  Future<void> _deleteAllTables() async {
    await db.transaction(() async {
      await db.delete(db.txTags).go();
      await db.delete(db.transactions).go();
      await db.delete(db.attachments).go();
      await db.delete(db.goals).go();
      await db.delete(db.budgets).go();
      await db.delete(db.tags).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.delete(db.journalMembers).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
    });
  }
}

/// 自动备份：开关开启时启动执行一次备份，保留最近 5 份轮转。
class AutoBackupService {
  AutoBackupService(this.db, {Future<String> Function()? dirProvider})
      : _dirProvider = dirProvider ?? _defaultDir;

  final AppDatabase db;
  final Future<String> Function() _dirProvider;

  static const String prefKey = 'auto_backup';
  static const int keepCount = 5;

  static Future<String> _defaultDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}/backups';
  }

  /// 备份目录路径（供备份页展示 / 打开文件夹）。
  static Future<String> dirPath() => _defaultDir();

  /// 开关与执行
  static Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(prefKey) ?? false;

  static Future<void> setEnabled(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(prefKey, value);

  /// 执行一次备份并轮转保留最近 5 份。
  Future<String?> runOnce() async {
    if (!await isEnabled()) return null;
    final dir = await _dirProvider();
    final bytes = await BackupService(db).exportBackup();
    final file =
        File('$dir/backup_${DateTime.now().millisecondsSinceEpoch}.zip');
    await file.create(recursive: true);
    await file.writeAsBytes(bytes);
    await _rotate(dir);
    return file.path;
  }

  Future<void> _rotate(String dir) async {
    final dirHandle = Directory(dir);
    if (!await dirHandle.exists()) return;
    final files = await dirHandle
        .list()
        .where((e) => e is File && e.path.endsWith('.zip'))
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    while (files.length > keepCount) {
      final oldest = files.removeAt(0);
      try {
        await oldest.delete();
      } catch (_) {}
    }
  }
}