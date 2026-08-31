import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import 'attachment_store.dart';
import 'transactions_providers.dart';

int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 记账页（改版 P3）：金额/类型（支出·收入·调账）/账户/分类/日期/标签/备注/附件。
class QuickEntryScreen extends ConsumerStatefulWidget {
  const QuickEntryScreen({super.key, this.initialType});

  /// 预设类型（如资产页调账入口传 'adjust'）。
  final String? initialType;

  @override
  ConsumerState<QuickEntryScreen> createState() => _QuickEntryScreenState();
}

class _QuickEntryScreenState extends ConsumerState<QuickEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _type;
  int? _accountId;
  int? _categoryId;
  bool _submitting = false;
  final _selectedTagIds = <int>{};
  DateTime _selectedDate = DateTime.now();
  final _pendingAttachments = <AttachmentData>[];
  AttachmentStore? _attachmentStore;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType ?? 'expense';
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<Category> _categoriesOf(String type) {
    final nodes = ref.watch(categoriesControllerProvider);
    return [
      for (final node in nodes)
        ..._allOf(node).where((c) => c.type == type),
    ];
  }

  List<Category> _allOf(CategoryNode node) => [
        node.category,
        ...node.children.expand((c) => _allOf(c)),
      ];

  /// 保存成功后重置表单（新一笔记账开始）。
  void _resetForm() {
    _amountCtrl.clear();
    _noteCtrl.clear();
    _type = 'expense';
    _accountId = null;
    _categoryId = null;
    _selectedTagIds.clear();
    _selectedDate = DateTime.now();
    _pendingAttachments.clear();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前没有账本')));
      return;
    }
    final accountId = _accountId;
    if (accountId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _submitting = true);
    try {
      final tx = await ref.read(transactionsControllerProvider.notifier).add(
            journalId: journalId,
            accountId: accountId,
            type: _type,
            amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
            categoryId: _type == 'adjust' ? null : _categoryId,
            datetime: _selectedDate,
            note: _noteCtrl.text.trim(),
            tagIds:
                _selectedTagIds.isEmpty ? null : _selectedTagIds.toList(),
          );
      for (final att in _pendingAttachments) {
        await _attachmentStore!.attachToTx(att.id, tx.id);
      }
      // 联动刷新（主页/账单/资产可见数据即时更新）
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      messenger.showSnackBar(const SnackBar(content: Text('记账成功')));
      setState(_resetForm);
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('记账失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _pickAttachments() async {
    final picks = await FilePicker.pickFiles(
      type: FileType.image,
      // ignore: deprecated_member_use (12.x 多选弃用提示；功能不受影响)
      allowMultiple: true,
    );
    if (picks.isEmpty) return;
    setState(() => _picking = true);
    try {
      _attachmentStore ??= AttachmentStore(ref.read(databaseProvider));
      for (final file in picks) {
        final bytes = await file.readAsBytes();
        try {
          final att = await _attachmentStore!.saveBytes(file.name, bytes);
          if (mounted) setState(() => _pendingAttachments.add(att));
        } on StateError catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(e.message)));
          }
        }
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeAttachment(AttachmentData att) {
    setState(() => _pendingAttachments.remove(att));
    _attachmentStore?.delete(att.id);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final activeAccounts = accounts.where((a) => a.active).toList();
    final categories = _categoriesOf(_type);

    return Scaffold(
      appBar: AppBar(title: const Text('记一笔')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _amountCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '金额（元）',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                final fen = _parseYuanToFen(value ?? '');
                if (fen == null) return '请输入有效金额';
                if (fen <= 0) return '金额必须大于0';
                if (fen > 999999999) return '金额过大';
                return null;
              },
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('支出')),
                ButtonSegment(value: 'income', label: Text('收入')),
                ButtonSegment(value: 'adjust', label: Text('调账')),
              ],
              selected: {_type},
              onSelectionChanged: (selection) {
                setState(() {
                  _type = selection.first;
                  _categoryId = null;
                });
              },
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (picked != null && mounted) {
                  setState(() {
                    _selectedDate = DateTime(
                      picked.year,
                      picked.month,
                      picked.day,
                      _selectedDate.hour,
                      _selectedDate.minute,
                    );
                  });
                }
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '日期',
                  border: OutlineInputBorder(),
                ),
                child: Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(_selectedDate),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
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
              onChanged: (value) => setState(() => _accountId = value),
              validator: (value) => value == null ? '请选择账户' : null,
            ),
            const SizedBox(height: 16),
            if (_type != 'adjust')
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
                onChanged: (value) => setState(() => _categoryId = value),
                validator: (value) => value == null ? '请选择分类' : null,
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('标签（可多选）',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in ref.watch(tagsControllerProvider))
                  FilterChip(
                    label: Text(tag.name),
                    selected: _selectedTagIds.contains(tag.id),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _selectedTagIds.add(tag.id);
                      } else {
                        _selectedTagIds.remove(tag.id);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _picking ? null : _pickAttachments,
                icon: const Icon(Icons.attach_file, size: 18),
                label: const Text('添加附件'),
              ),
            ),
            if (_pendingAttachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final att in _pendingAttachments)
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            att.data ?? Uint8List(0),
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const SizedBox(width: 72, height: 72),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: InkWell(
                            onTap: () => _removeAttachment(att),
                            child: const CircleAvatar(
                              radius: 10,
                              backgroundColor: Colors.black54,
                              child: Icon(Icons.close,
                                  size: 14, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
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
        ),
      ),
    );
  }
}