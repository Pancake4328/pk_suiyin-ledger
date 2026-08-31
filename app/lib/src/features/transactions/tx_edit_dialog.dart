import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import 'transactions_providers.dart';

int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 流水编辑对话框：金额/类型/分类/账户/备注（预填当前值），保存走 controller.update。
class TxEditDialog extends ConsumerStatefulWidget {
  const TxEditDialog({super.key, required this.tx});

  final Transaction tx;

  @override
  ConsumerState<TxEditDialog> createState() => _TxEditDialogState();
}

class _TxEditDialogState extends ConsumerState<TxEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late final String _type;
  int? _accountId;
  int? _categoryId;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
        text: (widget.tx.amount / 100).toStringAsFixed(2));
    _noteCtrl = TextEditingController(text: widget.tx.note);
    _type = widget.tx.type;
    _accountId = widget.tx.accountId;
    _categoryId = widget.tx.categoryId;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<Category> _allOf(CategoryNode node) => [
        node.category,
        ...node.children.expand((c) => _allOf(c)),
      ];

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final activeAccounts = accounts.where((a) => a.active).toList();
    final nodes = ref.watch(categoriesControllerProvider);
    final categories = [
      for (final node in nodes)
        ..._allOf(node).where((c) => c.type == _type),
    ];

    return AlertDialog(
      title: const Text('编辑流水'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: '金额（元）',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  final fen = _parseYuanToFen(v ?? '');
                  if (fen == null) return '请输入有效金额';
                  if (fen <= 0) return '金额必须大于0';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: _accountId,
                decoration: const InputDecoration(
                  labelText: '账户',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final a in activeAccounts)
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => _accountId = v),
                validator: (v) => v == null ? '请选择账户' : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: _categoryId,
                decoration: const InputDecoration(
                  labelText: '分类',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final c in categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
                validator: (v) => v == null ? '请选择分类' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  border: OutlineInputBorder(),
                ),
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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _submitting = true);
    try {
      await ref.read(transactionsControllerProvider.notifier).update(
            widget.tx.id,
            accountId: _accountId,
            amount: _parseYuanToFen(_amountCtrl.text) ?? widget.tx.amount,
            categoryId: _categoryId,
            note: _noteCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('流水已更新')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}