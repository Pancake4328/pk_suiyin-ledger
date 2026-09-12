import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../shared/back_exit_guard.dart';

int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 记账页（三步向导 + 转账）：① 选类型（支出/收入/转账——调账入口在资产页）→ ② 选分类（转账跳过）→ ③ 填单保存。
class QuickEntryScreen extends ConsumerStatefulWidget {
  const QuickEntryScreen({super.key, this.initialType});

  /// 预设类型（资产页调账入口传 'adjust'——直达表单）。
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
  int? _fromAccountId;
  int? _toAccountId;
  int? _categoryId;
  bool _submitting = false;
  final _selectedTagIds = <int>{};
  DateTime _selectedDate = DateTime.now();
  final _pendingAttachments = <AttachmentData>[];
  AttachmentStore? _attachmentStore;
  bool _picking = false;

  /// 向导步骤：0=类型选择，1=分类选择，2=填单保存。
  int _step = 0;

  static const _typeMeta = {
    'expense': ('支出', Icons.south_west, '记录花销，计入支出分类'),
    'income': ('收入', Icons.north_east, '记录进账，计入收入分类'),
    'transfer': ('转账', Icons.swap_horiz, '从一个账户转到另一个账户'),
    'adjust': ('调账', Icons.repeat, '余额调整（入口在资产页）'),
  };

  /// 记账页类型卡片只显示前三项（调账隐藏，入口在资产页二级页）。
  static const _typeCardOrder = [
    ('expense', '支出', Icons.south_west, '记录花销，计入支出分类'),
    ('income', '收入', Icons.north_east, '记录进账，计入收入分类'),
    ('transfer', '转账', Icons.swap_horiz, '从一个账户转到另一个账户'),
  ];

  @override
  void initState() {
    super.initState();
    _type = widget.initialType ?? 'expense';
    if (widget.initialType == 'adjust') {
      _step = 1; // 调账跳过分类直达表单
    }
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
      for (final node in nodes) ..._allOf(node).where((c) => c.type == type),
    ];
  }

  List<Category> _allOf(CategoryNode node) => [
        node.category,
        ...node.children.expand((c) => _allOf(c)),
      ];

  String get _typeLabel => _typeMeta[_type]!.$1;

  void _resetForm() {
    _amountCtrl.clear();
    _noteCtrl.clear();
    _accountId = null;
    _fromAccountId = null;
    _toAccountId = null;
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
    final messenger = ScaffoldMessenger.of(context);
    if (_type == 'transfer') {
      final fromId = _fromAccountId;
      final toId = _toAccountId;
      if (fromId == null || toId == null) {
        messenger.showSnackBar(
            const SnackBar(content: Text('请选择转出与转入账户')));
        return;
      }
      if (fromId == toId) {
        messenger.showSnackBar(
            const SnackBar(content: Text('转出与转入账户不能相同')));
        return;
      }
      setState(() => _submitting = true);
      try {
        await ref.read(transactionsControllerProvider.notifier).transfer(
              journalId: journalId,
              fromAccountId: fromId,
              toAccountId: toId,
              amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
              datetime: _selectedDate,
              note: _noteCtrl.text.trim(),
            );
        messenger.showSnackBar(const SnackBar(content: Text('转账成功')));
        setState(() {
          _step = 0;
          _type = 'expense';
          _resetForm();
        });
      } on StateError catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('转账失败：$e')));
      } finally {
        if (mounted) setState(() => _submitting = false);
      }
      return;
    }
    final accountId = _accountId;
    if (accountId == null) return;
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
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      messenger.showSnackBar(const SnackBar(content: Text('记账成功')));
      setState(() {
        _step = 0;
        _type = 'expense';
        _resetForm();
      });
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('记账失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 分类页内直接新建分类（创建后自动选中并进入表单）。
  Future<void> _createCategory() async {
    final messenger = ScaffoldMessenger.of(context);
    final nameCtrl = TextEditingController();
    final iconCtrl = TextEditingController(text: '📁');
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('新建$_typeLabel分类'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '名称', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: iconCtrl,
              decoration: const InputDecoration(
                  labelText: '图标（Emoji，可选）', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
              child: const Text('创建')),
        ],
      ),
    );
    nameCtrl.dispose();
    iconCtrl.dispose();
    if (created == null || created.isEmpty || !mounted) return;
    try {
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      if (journalId == null) {
        messenger.showSnackBar(const SnackBar(content: Text('当前没有账本')));
        return;
      }
      final cat = await ref
          .read(categoriesControllerProvider.notifier)
          .create(
            journalId: journalId,
            name: created,
            type: _type,
            icon: iconCtrl.text.trim().isEmpty ? '📁' : iconCtrl.text.trim(),
          );
      if (!mounted) return;
      setState(() {
        _categoryId = cat.id;
        _step = 2;
      });
      messenger.showSnackBar(const SnackBar(content: Text('分类已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _pickAttachments() async {
    final picks = await FilePicker.pickFiles(
      type: FileType.image,
      // ignore: deprecated_member_use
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
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_step > 0) {
          // 逐级回退属于一次导航：重置退出判定，避免跨页/跨步累积
          ref.read(backExitGuardProvider.notifier).reset();
          setState(() {
            if (_step == 2 && (_type == 'adjust' || _type == 'transfer')) {
              _step = 0; // 转账/调账跳过分类步，返回直达类型选择
            } else {
              _step -= 1;
            }
          });
          return;
        }
        // 第一级（类型选择）：与一级页共用同一退出判定（切页时统一重置，防误判）
        if (ref.read(backExitGuardProvider.notifier).registerPress()) {
          SystemNavigator.pop();
          return;
        }
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(const SnackBar(
            content: Text('再按一次返回退出应用'),
            duration: Duration(seconds: 2),
          ));
      },
      child: Scaffold(
        appBar: AppBar(
        leading: _step > 0
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _step =
                    _step == 2 && _type != 'adjust' ? 1 : 0),
              )
            : null,
        title: Text(_step == 0 ? '记一笔' : (_step == 1 ? '选择分类' : '记一笔')),
      ),
      body: switch (_step) {
        0 => _buildTypeStep(context),
        1 => _buildCategoryStep(context),
        _ => _buildFormStep(context),
      },
      ),
    );
  }

  Widget _buildTypeStep(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final (key, label, icon, desc) in _typeCardOrder)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: Icon(icon, size: 28, color: _typeColor(key)),
              title: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(desc),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _type = key;
                _categoryId = null;
                _step = key == 'transfer' ? 2 : 1;
              }),
            ),
          ),
      ],
    );
  }

  Color _typeColor(String type) => switch (type) {
        'expense' => Colors.red,
        'income' => Colors.green,
        'transfer' => Colors.blue,
        _ => Colors.orange,
      };

  Widget _buildCategoryStep(BuildContext context) {
    final categories = _categoriesOf(_type);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              Chip(label: Text('类型：$_typeLabel')),
              const Spacer(),
              Text('${categories.length} 个分类',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        Expanded(
          child: categories.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('该类型暂无分类'),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _createCategory,
                        icon:
                            const Icon(Icons.add_circle_outline, color: Colors.teal),
                        label: const Text('新建分类'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in categories)
                          SizedBox(
                            width: 78,
                            height: 62,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 6),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: () => setState(() {
                                _categoryId = c.id;
                                _step = 2;
                              }),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(c.icon,
                                      style: const TextStyle(fontSize: 18)),
                                  const SizedBox(height: 2),
                                  Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        SizedBox(
                          width: 78,
                          height: 62,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _createCategory,
                            child: const Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_circle_outline,
                                    color: Colors.teal, size: 18),
                                SizedBox(height: 2),
                                Text('新建分类',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildFormStep(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final activeAccounts = accounts.where((a) => a.active).toList();
    final categories = _categoriesOf(_type);
    final categoryName = categories
        .where((c) => c.id == _categoryId)
        .map((c) => c.name)
        .firstOrNull;
    final isTransfer = _type == 'transfer';

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _typeColor(_type).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isTransfer
                  ? '转账'
                  : '$_typeLabel · ${categoryName ?? '未选分类'}',
              style: TextStyle(
                  color: _typeColor(_type), fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _amountCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                const InputDecoration(labelText: '金额（元）', border: OutlineInputBorder()),
            validator: (value) {
              final fen = _parseYuanToFen(value ?? '');
              if (fen == null) return '请输入有效金额';
              if (fen <= 0) return '金额必须大于0';
              if (fen > 999999999) return '金额过大';
              return null;
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: InkWell(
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
                            _selectedDate.minute);
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: '日期', border: OutlineInputBorder()),
                    child: Text(
                      DateFormat('yyyy-MM-dd').format(_selectedDate),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                          hour: _selectedDate.hour,
                          minute: _selectedDate.minute),
                      builder: (ctx, child) => MediaQuery(
                        data: MediaQuery.of(ctx)
                            .copyWith(alwaysUse24HourFormat: true),
                        child: child!,
                      ),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _selectedDate = DateTime(
                            _selectedDate.year,
                            _selectedDate.month,
                            _selectedDate.day,
                            picked.hour,
                            picked.minute);
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: '时间', border: OutlineInputBorder()),
                    child: Text(
                      DateFormat('HH:mm').format(_selectedDate),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isTransfer) ...[
            DropdownButtonFormField<int>(
              initialValue: _fromAccountId,
              decoration:
                  const InputDecoration(labelText: '转出账户', border: OutlineInputBorder()),
              items: [
                for (final a in activeAccounts)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (value) => setState(() => _fromAccountId = value),
              validator: (value) => value == null ? '请选择转出账户' : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _toAccountId,
              decoration:
                  const InputDecoration(labelText: '转入账户', border: OutlineInputBorder()),
              items: [
                for (final a in activeAccounts)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (value) => setState(() => _toAccountId = value),
              validator: (value) => value == null ? '请选择转入账户' : null,
            ),
          ] else ...[
            DropdownButtonFormField<int>(
              initialValue: _accountId,
              decoration:
                  const InputDecoration(labelText: '账户', border: OutlineInputBorder()),
              items: [
                for (final a in activeAccounts)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (value) => setState(() => _accountId = value),
              validator: (value) => value == null ? '请选择账户' : null,
            ),
          ],
          if (!isTransfer) ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteCtrl,
              decoration:
                  const InputDecoration(labelText: '备注（可选）', border: OutlineInputBorder()),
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
          ],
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
                            child: Icon(Icons.close, size: 14, color: Colors.white),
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
                : Text(isTransfer ? '确认转账' : '保存'),
          ),
        ],
      ),
    );
  }
}