import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import '../home/home_screen.dart' show AddAccountDialog;
import '../transactions/quick_entry_screen.dart';
import 'accounts_management_screen.dart' show AccountEditDialog;
import 'accounts_providers.dart';

/// 资产页（改版 P3）：总资产卡 + 调账入口 + 账户列表（编辑/停用/删除）+ 新建账户。
class AssetsScreen extends ConsumerWidget {
  const AssetsScreen({super.key});

  static const _typeNames = {
    'cash': '现金',
    'savings': '银行卡',
    'credit': '信用卡',
    'wechat': '微信',
    'alipay': '支付宝',
    'other': '其他',
  };

  String _typeName(String type) => _typeNames[type] ?? type;

  String _fmt(int fen) =>
      (fen >= 0 ? '+' : '-') + formatFen(fen.abs());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsControllerProvider);
    final controller = ref.read(accountsControllerProvider.notifier);
    final total = accounts.fold<int>(
        0, (sum, a) => sum + (a.active ? a.balance : 0));

    return Scaffold(
      appBar: AppBar(title: const Text('资产')),
      body: accounts.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('还没有账户'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AddAccountDialog(),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('新建账户'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                // 总资产卡（含调账入口）
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('总资产',
                                style: TextStyle(fontSize: 12)),
                            const SizedBox(height: 4),
                            Text(
                              formatFen(total),
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const QuickEntryScreen(initialType: 'adjust'),
                          ),
                        ),
                        icon: const Icon(Icons.repeat),
                        label: const Text('调账'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final a in accounts)
                  ListTile(
                    leading: Text(a.icon,
                        style: const TextStyle(fontSize: 22)),
                    title: Text(
                      a.name +
                          (a.active ? '' : '（停用）'),
                      style: a.active
                          ? null
                          : const TextStyle(color: Colors.grey),
                    ),
                    subtitle: Text(_typeName(a.type)),
                    trailing: Text(
                      _fmt(a.balance),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: a.balance < 0
                            ? Colors.red
                            : Colors.teal,
                      ),
                    ),
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final action = await showDialog<String>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(a.name),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.of(ctx).pop('edit'),
                                child: const Text('编辑')),
                            TextButton(
                                onPressed: () => Navigator.of(ctx).pop('toggle'),
                                child: Text(a.active ? '停用' : '启用')),
                            TextButton(
                                onPressed: () => Navigator.of(ctx).pop('delete'),
                                child: const Text('删除',
                                    style: TextStyle(color: Colors.red))),
                            TextButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: const Text('取消')),
                          ],
                        ),
                      );
                      if (!context.mounted) return;
                      switch (action) {
                        case 'edit':
                          await showDialog<void>(
                            context: context,
                            builder: (_) => AccountEditDialog(account: a),
                          );
                        case 'toggle':
                          try {
                            await controller.toggleActive(a.id);
                            messenger.showSnackBar(SnackBar(
                                content: Text(a.active ? '已停用' : '已启用')));
                          } on StateError catch (e) {
                            messenger.showSnackBar(
                                SnackBar(content: Text(e.message)));
                          }
                        case 'delete':
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('删除账户'),
                              content: const Text('有流水的账户无法删除。确定删除？'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.of(c).pop(false),
                                    child: const Text('取消')),
                                FilledButton(
                                    onPressed: () => Navigator.of(c).pop(true),
                                    child: const Text('删除')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            try {
                              await controller.delete(a.id);
                              messenger.showSnackBar(
                                  SnackBar(content: Text('已删除')));
                            } on StateError catch (e) {
                              messenger.showSnackBar(
                                  SnackBar(content: Text(e.message)));
                            }
                          }
                        default:
                          break;
                      }
                    },
                  ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AddAccountDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('新建账户'),
                ),
              ],
            ),
    );
  }
}