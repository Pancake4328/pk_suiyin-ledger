import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database_provider.dart';
import '../auth/auth_providers.dart';
import '../categories/categories_management_screen.dart';
import '../tags/tags_management_screen.dart';
import 'wipe_service.dart';
import 'backup_page.dart';
import 'theme_page.dart';

/// 设置页：自动备份开关 + 一键清除。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _avatarEmoji = '🧑';

  @override
  void initState() {
    super.initState();
    _loadAvatar();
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
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('主题配色'),
            subtitle: const Text('内置 8 套配色，选择即生效'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ThemePage()),
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('备份与恢复'),
            subtitle: const Text('自动备份 / 立即备份 / 导出到文件 / 打开备份文件夹 / 从文件恢复'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BackupPage()),
            ),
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