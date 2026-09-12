import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database_provider.dart';
import '../auth/auth_providers.dart';
import '../categories/categories_management_screen.dart';
import '../tags/tags_management_screen.dart';
import 'wipe_service.dart';

/// 设置页：自动备份开关 + 一键清除。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _avatarEmoji = '🧑';
  bool? _autoBackup; // null = 尚未读取完成
  bool _backingUp = false;

  @override
  void initState() {
    super.initState();
    _loadAvatar();
    _loadAutoBackup();
  }

  /// 读取自动备份开关状态（读取完成前开关为禁用态，避免"点了没反应"）。
  Future<void> _loadAutoBackup() async {
    final enabled = await AutoBackupService.isEnabled();
    if (mounted) setState(() => _autoBackup = enabled);
  }

  /// 切换自动备份：先即时更新 UI（乐观反馈），再落盘，最后给出明确提示。
  Future<void> _toggleAutoBackup(bool value) async {
    setState(() => _autoBackup = value);
    await AutoBackupService.setEnabled(value);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(value
            ? '自动备份已开启：每次启动应用时自动备份（保留最近 5 份）'
            : '自动备份已关闭'),
        duration: const Duration(seconds: 2),
      ));
  }

  /// 立即备份一次（不受开关限制，执行后恢复原开关状态），给出成功/失败提示。
  Future<void> _backupNow() async {
    if (_backingUp) return;
    setState(() => _backingUp = true);
    final messenger = ScaffoldMessenger.of(context);
    final wasEnabled = await AutoBackupService.isEnabled();
    try {
      if (!wasEnabled) await AutoBackupService.setEnabled(true);
      final path = await AutoBackupService(ref.read(databaseProvider)).runOnce();
      if (!wasEnabled) await AutoBackupService.setEnabled(false);
      final name = path?.split('/').last;
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text(name == null ? '备份未执行（数据为空或开关异常）' : '备份完成：$name'),
          duration: const Duration(seconds: 3),
        ));
    } catch (e) {
      if (!wasEnabled) await AutoBackupService.setEnabled(false);
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('备份失败：$e')));
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<void> _loadAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final a = prefs.getString('avatar_emoji');
    if (a != null && mounted) setState(() => _avatarEmoji = a);
  }

  Future<void> _editAccount() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final input = TextEditingController(text: _avatarEmoji);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑账户信息'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: input,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '头像（Emoji，如 🧑 🐱 🐶）',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            const Text('用户名在注册时设定，暂不支持修改',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(input.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    input.dispose();
    if (saved == null || saved.isEmpty || !mounted) return;
    await prefs.setString('avatar_emoji', saved);
    if (mounted) setState(() => _avatarEmoji = saved);
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.read(databaseProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          // 账户信息（用户名 + 头像）
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    Theme.of(context).colorScheme.primaryContainer,
                child: Text(_avatarEmoji,
                    style: const TextStyle(fontSize: 20)),
              ),
              title: Text(
                  ref.watch(authControllerProvider).user?.username ??
                      '未登录'),
              subtitle: const Text('账户信息'),
              trailing: const Icon(Icons.edit_outlined, size: 20),
              onTap: _editAccount,
            ),
          ),
          const SizedBox(height: 4),
          const Text('分类与标签', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('分类管理'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('分类管理')),
                  body: const CategoriesManagementScreen(),
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.label_outline),
            title: const Text('标签管理'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('标签管理')),
                  body: const TagsManagementScreen(),
                ),
              ),
            ),
          ),
          const Divider(),
          SwitchListTile(
            title: const Text('自动备份'),
            subtitle: const Text('启动后自动备份数据（保留最近 5 份）'),
            value: _autoBackup ?? false,
            onChanged: _autoBackup == null ? null : _toggleAutoBackup,
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('立即备份一次'),
            subtitle: Text(_backingUp ? '备份中…' : '导出全部数据（含附件）为备份文件'),
            trailing: _backingUp
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _backingUp ? null : _backupNow,
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.red),
            title: const Text('一键清除所有数据',
                style: TextStyle(color: Colors.red)),
            subtitle: const Text('删除全部账本/账户/流水/附件并重置'),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              final nav = Navigator.of(context);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('一键清除'),
                  content: const Text('将删除全部数据（含附件文件），且无法恢复。确定继续？'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('清除')),
                  ],
                ),
              );
              if (ok == true) {
                await WipeService(db).wipeAll();
                ref.read(authControllerProvider.notifier).logout();
                nav.pop();
                messenger.showSnackBar(
                    const SnackBar(content: Text('已清除全部数据')));
              }
            },
          ),
          const Divider(),
          const Text('账户', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text('退出登录', style: TextStyle(color: Colors.red)),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              final nav = Navigator.of(context);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('退出登录'),
                  content: const Text('确定退出当前账号？'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('退出')),
                  ],
                ),
              );
              if (ok == true) {
                nav.popUntil((r) => r.isFirst);
                ref.read(authControllerProvider.notifier).logout();
                messenger.showSnackBar(const SnackBar(content: Text('已退出登录')));
              }
            },
          ),
        ],
      ),
    );
  }
}