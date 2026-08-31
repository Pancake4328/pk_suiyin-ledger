import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../auth/auth_providers.dart';
import '../categories/categories_management_screen.dart';
import '../tags/tags_management_screen.dart';
import 'wipe_service.dart';

/// 设置页：自动备份开关 + 一键清除。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(databaseProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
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
          FutureBuilder<bool>(
            future: AutoBackupService.isEnabled(),
            builder: (context, snapshot) {
              final enabled = snapshot.data ?? false;
              return SwitchListTile(
                title: const Text('自动备份'),
                subtitle: const Text('启动后自动备份数据（保留最近 5 份）'),
                value: enabled,
                onChanged: (v) => AutoBackupService.setEnabled(v),
              );
            },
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