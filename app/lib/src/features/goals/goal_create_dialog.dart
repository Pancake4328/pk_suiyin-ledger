import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../accounts/accounts_providers.dart';
import '../journals/journals_providers.dart';
import 'goals_providers.dart';

/// 新建目标对话框（批4 语义：名称/目标金额/目标账户/截止日期 必选）。
class GoalCreateDialog extends ConsumerStatefulWidget {
  const GoalCreateDialog({super.key});

  @override
  ConsumerState<GoalCreateDialog> createState() => _GoalCreateDialogState();
}

class _GoalCreateDialogState extends ConsumerState<GoalCreateDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _iconCtrl = TextEditingController(text: '🎯');
  int? _accountId;
  DateTime? _deadline;
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_accountId == null) {
      messenger.showSnackBar(const SnackBar(content: Text('请选择目标账户')));
      return;
    }
    if (_deadline == null) {
      messenger.showSnackBar(const SnackBar(content: Text('请选择截止日期')));
      return;
    }
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      messenger.showSnackBar(const SnackBar(content: Text('当前没有账本')));
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref.read(goalsControllerProvider.notifier).create(
            journalId: journalId,
            name: _nameCtrl.text.trim(),
            targetAmount:
                ((double.tryParse(_amountCtrl.text.trim()) ?? 0) * 100).round(),
            accountId: _accountId,
            deadline: _deadline,
            icon: _iconCtrl.text.trim().isEmpty ? '🎯' : _iconCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('目标已创建')));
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
    final accounts = ref.watch(accountsControllerProvider);
    return AlertDialog(
      title: const Text('新建目标'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                    labelText: '名称', border: OutlineInputBorder()),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? '请输入名称' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: '目标金额（元）', border: OutlineInputBorder()),
                validator: (v) {
                  final x = double.tryParse((v ?? '').trim());
                  if (x == null || x <= 0) return '请输入有效金额';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _accountId,
                decoration: const InputDecoration(
                    labelText: '目标账户', border: OutlineInputBorder()),
                items: [
                  for (final a in accounts.where((a) => a.active))
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => _accountId = v),
                validator: (v) => v == null ? '请选择目标账户' : null,
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _deadline ?? now.add(const Duration(days: 30)),
                    firstDate: now,
                    lastDate: DateTime(now.year + 10),
                  );
                  if (picked != null && mounted) {
                    setState(() => _deadline = picked);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                      labelText: '截止日期', border: OutlineInputBorder()),
                  child: Text(
                    _deadline == null
                        ? '请选择'
                        : DateFormat('yyyy-MM-dd').format(_deadline!),
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _iconCtrl,
                decoration: const InputDecoration(
                    labelText: '图标（Emoji，可选）', border: OutlineInputBorder()),
              ),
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
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存'),
        ),
      ],
    );
  }
}