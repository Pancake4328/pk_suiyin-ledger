import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/progress_dialog.dart';
import '../../shared/data_revision.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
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
    showAppToast(context, message);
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
  ///
  /// 三十九期 F4：导出过程显示进度（导出数据 → 打包附件 → 压缩）。
  Future<void> _exportBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await runWithProgressDialog<Uint8List?>(
        context,
        title: '正在导出备份',
        cancellable: false,
        task: (report) => BackupService(ref.read(databaseProvider)).exportBackup(
          onProgress: (processed, total, stage) =>
              report.update(processed, total: total, stage: stage),
        ),
      );
      if (bytes == null) return;
      if (!mounted) return;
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
      if (!mounted) return;
      // 三十九期 F4：恢复过程显示进度（解压 → 逐表 → 重算余额 → 附件）
      final result = await runWithProgressDialog<BackupRestoreResult?>(
        context,
        title: '正在恢复备份',
        cancellable: false,
        task: (report) =>
            BackupService(ref.read(databaseProvider)).restoreBackup(
          bytes,
          onProgress: (processed, total, stage) =>
              report.update(processed, total: total, stage: stage),
        ),
      );
      if (!mounted) return;
      if (result == null) {
        _toast('恢复已取消');
        return;
      }
      // 四十期 F2：恢复是批量写库 → 广播，让各页面自动刷新
      ref.read(dataRevisionProvider.notifier).bump();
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
    // 三十二期 F3（I4）：由「平铺 ListTile」改为**分组圆角卡片**，与图标管理 /
    // 关于软件同风格、同令牌（SoftGroupCard + SoftListTile）。
    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          24,
        ),
        children: [
          SoftGroupCard(
            title: '自动备份',
            children: [
              SoftListTile(
                icon: Icons.autorenew,
                title: '自动备份',
                subtitle: '启动后自动备份数据（保留最近 5 份）',
                trailing: Switch(
                  value: _autoBackup ?? false,
                  onChanged: disabled ? null : _toggleAutoBackup,
                ),
                onTap: disabled
                    ? null
                    : () => _toggleAutoBackup(!(_autoBackup ?? false)),
              ),
              SoftListTile(
                icon: Icons.backup_outlined,
                title: '立即备份一次',
                subtitle: _busy ? '处理中…' : '备份到应用内目录（保留最近 5 份）',
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: AppTokens.textTertiary,
                      ),
                onTap: _busy ? null : _backupNow,
              ),
              SoftListTile(
                icon: Icons.save_alt,
                title: '导出备份文件',
                subtitle: '保存为 zip，可自行选择手机的 Download 文件夹',
                showChevron: true,
                onTap: _busy ? null : _exportBackup,
              ),
              SoftListTile(
                icon: Icons.folder_open,
                title: '打开备份文件夹',
                subtitle: _dir.isEmpty ? '读取中…' : _dir,
                showChevron: true,
                onTap: _dir.isEmpty ? null : _openFolder,
              ),
            ],
          ),
          SoftGroupCard(
            title: '恢复',
            children: [
              SoftListTile(
                icon: Icons.restore,
                title: '从备份文件恢复',
                subtitle: '选择 zip 备份文件，恢复后覆盖当前全部数据',
                showChevron: true,
                onTap: _busy ? null : _restoreFromFile,
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              '说明：自动备份与「立即备份一次」写入应用内目录；「导出备份文件」用于把备份另存到手机公共目录（如 Download）。恢复操作不可撤销，请谨慎使用。',
              style: TextStyle(
                  fontSize: AppTokens.fontTileSubtitle,
                  height: 1.5,
                  color: AppTokens.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}
