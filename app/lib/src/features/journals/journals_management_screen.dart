import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'journals_controller.dart';
import 'journals_providers.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../accounts/accounts_providers.dart';
import '../transactions/transactions_providers.dart';
import '../budgets/budgets_providers.dart';
import '../goals/goals_providers.dart';
import '../categories/categories_providers.dart';

/// 账本管理页：列表（名称/图标/默认标记/当前标记），新建/编辑/切换/删除。
class JournalsManagementScreen extends ConsumerWidget {
  const JournalsManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journals = ref.watch(journalsControllerProvider);
    final controller = ref.read(journalsControllerProvider.notifier);
    final currentId = controller.currentJournalId;
    return Scaffold(
      appBar: AppBar(title: const Text('账本管理')),
      body: journals.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.menu_book_outlined,
                title: '暂无账本',
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gapPage,
                12,
                AppTokens.gapPage,
                12,
              ),
              children: [
                SoftGroupCard(
                  title: '账本',
                  children: [
                    for (final j in journals)
                      SoftListTile(
                        leading: StoredIcon(j.icon,
                            size: 24, fallback: AppIcons.fallbackCategory),
                        title: j.name,
                        subtitle: [
                          if (j.isDefault) '默认',
                          if (j.id == currentId) '当前',
                        ].join(' · '),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (j.id != currentId)
                              IconButton(
                                tooltip: '切换当前',
                                icon: const Icon(Icons.swap_horiz),
                                onPressed: () async {
                                  controller.setCurrentJournal(j.id);
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  await ref
                                      .read(journalsControllerProvider.notifier)
                                      .load();
                                  await ref
                                      .read(accountsControllerProvider.notifier)
                                      .load();
                                  await ref
                                      .read(transactionsControllerProvider
                                          .notifier)
                                      .load();
                                  await ref
                                      .read(budgetsControllerProvider.notifier)
                                      .load();
                                  await ref
                                      .read(goalsControllerProvider.notifier)
                                      .load();
                                  await ref
                                      .read(categoriesControllerProvider
                                          .notifier)
                                      .load();
                                  messenger.showSnackBar(SnackBar(
                                      content: Text('已切换到「${j.name}」')));
                                },
                              ),
                            IconButton(
                              tooltip: '编辑',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => JournalEditDialog(
                                    controller: controller, journal: j),
                              ),
                            ),
                            IconButton(
                              tooltip: '删除',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final messenger =
                                    ScaffoldMessenger.of(context);
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('删除账本'),
                                    content: Text(
                                        '确定删除账本「${j.name}」？有流水的账本无法删除。'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(false),
                                          child: const Text('取消')),
                                      FilledButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(true),
                                          child: const Text('删除')),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  try {
                                    await controller.delete(j.id);
                                    messenger.showSnackBar(SnackBar(
                                        content: Text('已删除「${j.name}」')));
                                  } on StateError catch (e) {
                                    messenger.showSnackBar(
                                        SnackBar(content: Text(e.message)));
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => JournalEditDialog(controller: controller),
        ),
        icon: const Icon(Icons.add),
        label: const Text('新建账本'),
      ),
    );
  }
}

/// 账本编辑/新建对话框（名称/图标）。
class JournalEditDialog extends ConsumerStatefulWidget {
  const JournalEditDialog({super.key, required this.controller, this.journal});

  final JournalsController controller;
  final JournalBrief? journal;

  @override
  ConsumerState<JournalEditDialog> createState() => _JournalEditDialogState();
}

class _JournalEditDialogState extends ConsumerState<JournalEditDialog> {
  late final bool _isEdit;
  late final TextEditingController _nameCtrl;
  String? _pickedIcon;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.journal != null;
    _nameCtrl = TextEditingController(text: widget.journal?.name ?? '');
    _pickedIcon = widget.journal?.icon;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_nameCtrl.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('请输入账本名称')));
      return;
    }
    setState(() => _submitting = true);
    try {
      if (_isEdit) {
        await widget.controller.update(
          widget.journal!.id,
          name: _nameCtrl.text.trim(),
          icon: _pickedIcon,
        );
      } else {
        await widget.controller.create(
          _nameCtrl.text.trim(),
          icon: _pickedIcon ?? 'material:category',
        );
      }
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(
          SnackBar(content: Text(_isEdit ? '账本已更新' : '账本已创建')));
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
      title: Text(_isEdit ? '编辑账本' : '新建账本'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            const SizedBox(height: 16),
            IconPickerField(
              value: _pickedIcon,
              fallback: AppIcons.fallbackCategory,
              onChanged: (v) => setState(() => _pickedIcon = v),
            ),
          ],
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
