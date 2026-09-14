import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../journals/journals_providers.dart';
import '../../shared/amount_format.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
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

/// 账户管理页：列表（余额/停用标记）+ 编辑/新建对话框 + 停用切换 + 删除。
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
              padding: const EdgeInsets.all(12),
              children: [
                for (final entry in _accountTypes.entries)
                  if (accounts.any((a) => a.type == entry.value))
                    SoftGroupCard(
                      title: entry.key,
                      children: [
                        for (final a
                            in accounts.where((a) => a.type == entry.value))
                          SoftListTile(
                            leading: Text(a.icon,
                                style: const TextStyle(fontSize: 24)),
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
                                          await showDialog<void>(
                                            context: context,
                                            builder: (_) => AccountEditDialog(
                                              account: a,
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

/// 账户编辑对话框：新建（含初始余额/卡号输入）与编辑（停用开关；卡号已绑定提示）。
class AccountEditDialog extends ConsumerStatefulWidget {
  const AccountEditDialog({super.key, this.account});

  final AccountBrief? account;

  @override
  ConsumerState<AccountEditDialog> createState() => _AccountEditDialogState();
}

class _AccountEditDialogState extends ConsumerState<AccountEditDialog> {
  late final bool _isEdit;
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _cardNoCtrl;
  late final TextEditingController _iconCtrl;
  String _type = 'cash';
  bool _active = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.account != null;
    _nameCtrl = TextEditingController(text: widget.account?.name ?? '');
    _balanceCtrl = TextEditingController();
    _cardNoCtrl = TextEditingController();
    _iconCtrl = TextEditingController(text: widget.account?.icon ?? '💳');
    _type = widget.account?.type ?? 'cash';
    _active = widget.account?.active ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    _cardNoCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  int? _parseYuanToFen(String text) {
    final value = double.tryParse(text.trim());
    if (value == null) return null;
    return (value * 100).round();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(accountsControllerProvider.notifier);
    setState(() => _submitting = true);
    try {
      if (_isEdit) {
        await notifier.update(
          widget.account!.id,
          name: _nameCtrl.text.trim(),
          type: _type,
          icon: _iconCtrl.text.trim().isEmpty ? null : _iconCtrl.text.trim(),
          active: _active,
          cardNo: _cardNoCtrl.text.trim().isEmpty
              ? null
              : _cardNoCtrl.text.trim(),
        );
      } else {
        final journalId =
            ref.read(journalsControllerProvider.notifier).currentJournalId;
        if (journalId == null) {
          messenger.showSnackBar(
              const SnackBar(content: Text('当前没有账本')));
          return;
        }
        await notifier.create(
          journalId: journalId,
          name: _nameCtrl.text.trim(),
          type: _type,
          icon: _iconCtrl.text.trim().isEmpty ? '💳' : _iconCtrl.text.trim(),
          initialBalance:
              _balanceCtrl.text.trim().isEmpty ? 0 : _parseYuanToFen(_balanceCtrl.text) ?? 0,
          cardNo: _cardNoCtrl.text.trim().isEmpty
              ? null
              : _cardNoCtrl.text.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
          content: Text(_isEdit ? '账户已更新' : '账户已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit ? '编辑账户' : '新建账户'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? '请输入名称' : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: '类型'),
                items: [
                  for (final e in _accountTypes.entries)
                    DropdownMenuItem(value: e.value, child: Text(e.key)),
                ],
                onChanged: (v) => setState(() => _type = v ?? 'cash'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _iconCtrl,
                decoration:
                    const InputDecoration(labelText: '图标（Emoji，可选）'),
              ),
              if (!_isEdit) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _balanceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '初始余额（元，可为空）'),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _cardNoCtrl,
                decoration: InputDecoration(
                  labelText: _isEdit ? '卡号（已绑定，留空不修改）' : '卡号（可选）',
                ),
              ),
              if (_isEdit) ...[
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('启用账户'),
                  value: _active,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => setState(() => _active = v),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('保存'),
        ),
      ],
    );
  }
}
