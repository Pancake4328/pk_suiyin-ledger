import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../import_export/backup_service.dart';
import 'wipe_service.dart';

/// 备份与恢复（十一期 R3）：把备份相关能力集中到二级页面。
/// - 自动备份开关（启动时自动备份，保留最近 5 份）
/// - 立即备份（写入应用内备份目录）/ 导出备份文件（自选位置，可存到 Download）
/// - 打开备份文件夹（Intent 唤起文件管理器，失败降级为复制路径）
/// - 从备份文件恢复（二次确认后清库重灌）
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  /// 设置域统一字号（二十四期 F3）：条目行标题/副标题对齐分类管理基准。
  static const TextStyle _titleStyle = TextStyle(
    fontSize: AppTokens.fontTileTitle,
    fontWeight: FontWeight.w500,
  );
  static const TextStyle _subtitleStyle =
      TextStyle(fontSize: AppTokens.fontTileSubtitle);

  bool? _autoBackup; // null = 读取中
  bool _busy = false;
  String _dir = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await AutoBackupService.isEnabled();
    final dir = await AutoBackupService.dirPath();
    if (!mounted) return;
    setState(() {
      _autoBackup = enabled;
      _dir = dir;
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _nameOf(String path) => path.split('/').last;

  /// 自动备份开关：受控 + 即时反馈。
  Future<void> _toggleAutoBackup(bool value) async {
    setState(() => _autoBackup = value);
    await AutoBackupService.setEnabled(value);
    if (!mounted) return;
    _toast(value ? '自动备份已开启：每次启动应用时自动备份（保留最近 5 份）' : '自动备份已关闭');
  }

  /// 立即备份到应用内备份目录（保留最近 5 份）。
  Future<void> _backupNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path =
          await AutoBackupService(ref.read(databaseProvider)).runOnce();
      if (!mounted) return;
      _toast(path == null ? '备份未执行' : '已备份：${_nameOf(path)}');
    } catch (e) {
      if (mounted) _toast('备份失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 导出备份文件：SAF 保存对话框（可自行选择手机的 Download 文件夹）。
  Future<void> _exportBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes =
          await BackupService(ref.read(databaseProvider)).exportBackup();
      final name =
          '记账备份_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.zip';
      final uri = await FilePicker.saveFile(
        dialogTitle: '导出备份（可选择 Download 文件夹）',
        fileName: name,
        bytes: bytes,
      );
      if (!mounted) return;
      _toast(uri == null ? '已取消导出' : '已导出：${_nameOf(uri.toFilePath())}');
    } catch (e) {
      if (mounted) _toast('导出失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 打开备份文件夹：Intent 唤起文件管理器；失败/不支持时降级复制路径。
  Future<void> _openFolder() async {
    if (_dir.isEmpty) return;
    var opened = false;
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: 'file://$_dir',
        flags: <int>[Flag.FLAG_GRANT_READ_URI_PERMISSION],
      );
      await intent.launch();
      opened = true;
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: _dir));
      if (mounted) {
        _toast('无法直接打开文件夹，已复制路径，可在文件管理器中粘贴定位');
      }
    }
  }

  /// 从备份文件恢复（二次确认 → 清库重灌 + 附件还原）。
  Future<void> _restoreFromFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles();
      final bytes = picked.isEmpty ? null : await picked.single.readAsBytes();
      if (bytes == null) return;
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('从备份恢复'),
          content: const Text('恢复会清空当前全部数据并以备份内容替换，且无法撤销。确定继续？'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('恢复')),
          ],
        ),
      );
      if (ok != true) return;
      final result =
          await BackupService(ref.read(databaseProvider)).restoreBackup(bytes);
      if (!mounted) return;
      final warn =
          result.warnings.isEmpty ? '' : '（${result.warnings.join('；')}）';
      _toast('恢复完成：流水 ${result.transactions} 条、附件 ${result.attachments} 个$warn');
    } catch (e) {
      if (mounted) _toast('恢复失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _autoBackup == null;
    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('自动备份',
                style: TextStyle(
                    fontSize: AppTokens.fontTileSubtitle, color: Colors.grey)),
          ),
          SwitchListTile(
            title: const Text('自动备份', style: _titleStyle),
            subtitle:
                const Text('启动后自动备份数据（保留最近 5 份）', style: _subtitleStyle),
            value: _autoBackup ?? false,
            onChanged: disabled ? null : _toggleAutoBackup,
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('立即备份一次', style: _titleStyle),
            subtitle: Text(_busy ? '处理中…' : '备份到应用内目录（保留最近 5 份）',
                style: _subtitleStyle),
            trailing: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _busy ? null : _backupNow,
          ),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: const Text('导出备份文件', style: _titleStyle),
            subtitle: const Text('保存为 zip，可自行选择手机的 Download 文件夹',
                style: _subtitleStyle),
            onTap: _busy ? null : _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.folder_open),
            title: const Text('打开备份文件夹', style: _titleStyle),
            subtitle: Text(_dir.isEmpty ? '读取中…' : _dir,
                style: _subtitleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            onTap: _dir.isEmpty ? null : _openFolder,
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('从备份文件恢复', style: _titleStyle),
            subtitle: const Text('选择 zip 备份文件，恢复后覆盖当前全部数据',
                style: _subtitleStyle),
            onTap: _busy ? null : _restoreFromFile,
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              '说明：自动备份与「立即备份一次」写入应用内目录；「导出备份文件」用于把备份另存到手机公共目录（如 Download）。恢复操作不可撤销，请谨慎使用。',
              style: TextStyle(
                  fontSize: AppTokens.fontTileSubtitle, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }
}
