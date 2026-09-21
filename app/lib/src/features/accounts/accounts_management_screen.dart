import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import 'account_form_screen.dart';
import 'accounts_controller.dart';
import 'accounts_providers.dart';

const _accountTypes = {
  '现金': 'cash',
  '银行卡': 'savings',
  '信用卡': 'credit',
  '微信': 'wechat',
  '支付宝': 'alipay',
  '其他': 'other',
};

/// 账户管理页：列表（余额/停用标记）+ 编辑/新建表单页 + 停用切换 + 删除。
class AccountsManagementScreen extends ConsumerWidget {
  const AccountsManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('账户管理')),
      body: accounts.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: '暂无账户',
              ),
            )
          : ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.gapPage,
                vertical: 12,
              ),
              children: [
                for (final entry in _accountTypes.entries)
                  if (accounts.any((a) => a.type == entry.value))
                    SoftGroupCard(
                      title: entry.key,
                      children: [
                        for (final a
                            in accounts.where((a) => a.type == entry.value))
                          SoftListTile(
                            leading: StoredIcon(a.icon,
                                size: 24, fallback: AppIcons.fallbackAccount),
                            title: a.name,
                            subtitle: a.active ? null : '已停用',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  formatFen(a.balance),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                PopupMenuButton<String>(
                                  onSelected: (action) async {
                                    final messenger =
                                        ScaffoldMessenger.of(context);
                                    try {
                                      switch (action) {
                                        case 'edit':
                                          await Navigator.of(context).push<bool>(
                                            MaterialPageRoute(
                                              builder: (_) => AccountFormScreen(
                                                account: _accountOf(a),
                                              ),
                                            ),
                                          );
                                        case 'toggle':
                                          await ref
                                              .read(accountsControllerProvider
                                                  .notifier)
                                              .toggleActive(a.id);
                                        case 'delete':
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              title: const Text('删除账户'),
                                              content:
                                                  Text('确定删除账户「${a.name}」？'),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.of(ctx)
                                                          .pop(false),
                                                  child: const Text('取消'),
                                                ),
                                                FilledButton(
                                                  onPressed: () =>
                                                      Navigator.of(ctx)
                                                          .pop(true),
                                                  child: const Text('删除'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (ok == true) {
                                            await ref
                                                .read(accountsControllerProvider
                                                    .notifier)
                                                .delete(a.id);
                                            messenger.showSnackBar(SnackBar(
                                                content:
                                                    Text('已删除「${a.name}」')));
                                          }
                                      }
                                    } on StateError catch (e) {
                                      messenger.showSnackBar(
                                          SnackBar(content: Text(e.message)));
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                        value: 'edit', child: Text('编辑')),
                                    PopupMenuItem(
                                      value: 'toggle',
                                      child: Text(a.active ? '停用' : '启用'),
                                    ),
                                    const PopupMenuItem(
                                        value: 'delete', child: Text('删除')),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
              ],
            ),
    );
  }
}

/// AccountBrief → Account（表单编辑用；卡号密文由账户控制器在保存时保持原值）。
Account _accountOf(AccountBrief a) => Account(
      id: a.id,
      journalId: a.journalId,
      name: a.name,
      type: a.type,
      initialBalance: a.initialBalance,
      balance: a.balance,
      icon: a.icon,
      color: a.color,
      active: a.active,
      note: a.note,
    );
