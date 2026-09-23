import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_providers.dart';
import 'attachment_store.dart';
import 'recurrence.dart';
import 'recurrence_service.dart';
import 'transactions_controller.dart';
import 'transactions_providers.dart';
import 'tx_edit_screen.dart';

/// 流水详情二级页（七期 S2）：顶部类型+金额卡 → 字段 → 底部操作横排（设周期/生成下一笔/编辑/删除）。
class TxDetailScreen extends ConsumerStatefulWidget {
  const TxDetailScreen({super.key, required this.brief});

  final TransactionBrief brief;

  @override
  ConsumerState<TxDetailScreen> createState() => _TxDetailScreenState();
}

class _TxDetailScreenState extends ConsumerState<TxDetailScreen> {
  TransactionBrief? _brief;

  @override
  void initState() {
    super.initState();
    _brief = widget.brief;
  }

  static const _typeNames = {
    'expense': '支出',
    'income': '收入',
    'transfer_out': '转账',
    'transfer_in': '转账',
    'adjust': '调账',
  };

  String _typeName(String t) => _typeNames[t] ?? t;

  String _amountText(TransactionBrief t) {
    final colorType = t.type;
    final sign =
        (colorType == 'expense' ||
            colorType == 'transfer_out' ||
            colorType == 'adjust')
        ? '-'
        : '+';
    return '$sign${formatFen(t.amount)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = _brief;
    if (t == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('流水')),
        body: const Center(
          child: EmptyState(icon: Icons.receipt_long_outlined, title: '流水不存在'),
        ),
      );
    }
    final accounts = ref.watch(accountsControllerProvider);
    final account = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final catNodes = ref.watch(categoriesControllerProvider);
    final categoryMap = <int, String>{
      for (final node in _flattenCat(catNodes))
        node.category.id: node.category.name,
    };
    final categoryPathNames = buildCategoryPathNames(catNodes);
    final isTransfer = t.type == 'transfer_out' || t.type == 'transfer_in';
    final color = AppTokens.colorForTxType(
      t.type,
      amountSign: t.amount.sign,
    );

    return Scaffold(
      appBar: AppBar(title: Text(_typeName(t.type))),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(
              horizontal: AppTokens.gapPage,
              vertical: 12,
            ),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_typeName(t.type)} · ${categoryPathNames[t.categoryId] ?? categoryMap[t.categoryId] ?? (isTransfer ? '转账' : '未分类')}',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 4),
                AmountText(_amountText(t), size: AmountSize.hero, color: color),
                const SizedBox(height: 4),
                Text(
                  '${account?.name ?? '未知账户'} · ${DateFormat('yyyy-MM-dd HH:mm').format(t.datetime)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(
                left: AppTokens.gapPage,
                right: AppTokens.gapPage,
                bottom: 24,
              ),
              children: [
                SectionCard(
                  title: '记账信息',
                  margin: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _infoRow(
                        context,
                        '分类',
                        categoryPathNames[t.categoryId] ??
                            categoryMap[t.categoryId] ??
                            (isTransfer ? '转账' : '未分类'),
                      ),
                      _infoRow(context, '账户', account?.name ?? '未知账户'),
                      _infoRow(
                        context,
                        '日期',
                        DateFormat('yyyy-MM-dd HH:mm').format(t.datetime),
                      ),
                      _infoRow(
                        context,
                        '来源',
                        Recurrence.fromJson(t.recurrence) != null ? '循环' : '手动',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: '备注',
                  margin: EdgeInsets.zero,
                  child: Text(t.note.isEmpty ? '—' : t.note),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: '标签',
                  margin: EdgeInsets.zero,
                  child: _tagsSection(t.id),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: '附件',
                  margin: EdgeInsets.zero,
                  child: _attachmentsSection(t.id),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SoftButton(
                        label: '设为周期',
                        icon: Icons.repeat,
                        variant: SoftButtonVariant.secondary,
                        expand: true,
                        onPressed: isTransfer ? null : _setRecurrence,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SoftButton(
                        label: '生成下一笔',
                        icon: Icons.auto_awesome,
                        variant: SoftButtonVariant.secondary,
                        expand: true,
                        onPressed: isTransfer ? null : _generateNext,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SoftButton(
                        label: '编辑',
                        icon: Icons.edit,
                        variant: SoftButtonVariant.secondary,
                        expand: true,
                        onPressed: _edit,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SoftButton(
                        label: '删除',
                        icon: Icons.delete_outline,
                        variant: SoftButtonVariant.danger,
                        expand: true,
                        onPressed: _delete,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(label, style: const TextStyle(color: Colors.grey)),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _tagsSection(int txId) {
    return FutureBuilder<List<String>>(
      future: _loadTags(txId),
      builder: (context, snapshot) {
        final tags = snapshot.data ?? const <String>[];
        if (tags.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            spacing: 6,
            children: [
              for (final name in tags)
                Chip(label: Text(name, style: const TextStyle(fontSize: 12))),
            ],
          ),
        );
      },
    );
  }

  Future<List<String>> _loadTags(int txId) async {
    final db = ref.read(databaseProvider);
    final refs = await (db.select(
      db.txTags,
    )..where((q) => q.txId.equals(txId))).get();
    final names = <String>[];
    for (final r in refs) {
      final tag = await (db.select(
        db.tags,
      )..where((q) => q.id.equals(r.tagId))).getSingleOrNull();
      if (tag != null) names.add(tag.name);
    }
    return names;
  }

  Widget _attachmentsSection(int txId) {
    return FutureBuilder<List<AttachmentData>>(
      future: AttachmentStore(ref.read(databaseProvider))
          .listForTxWithBytes(txId),
      builder: (context, snapshot) {
        final list = snapshot.data ?? const [];
        if (list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('附件', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final att in list)
                    InkWell(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => Dialog(
                          child: Image.memory(
                            att.data ?? Uint8List(0),
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      child: ClipRRect(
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
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _setRecurrence() async {
    final t = _brief!;
    final messenger = ScaffoldMessenger.of(context);
    Recurrence? existing;
    try {
      final db = ref.read(databaseProvider);
      final row = await (db.select(
        db.transactions,
      )..where((q) => q.id.equals(t.id))).getSingleOrNull();
      existing = Recurrence.fromJson(row?.recurrence);
    } catch (_) {
      // 读取既有规则失败时按新建处理
    }
    if (!mounted) return;
    final freq = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('设为周期'),
        children: [
          for (final f in const [
            ('daily', '每天'),
            ('monthly', '每月'),
            ('weekly', '每周'),
            ('yearly', '每年'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(f.$1),
              child: Text(f.$2),
            ),
        ],
      ),
    );
    if (freq == null || !mounted) return;
    final isDaily = freq == 'daily';
    final dayCtrl = TextEditingController(
      text: !isDaily && existing != null && existing.freq == freq
          ? '${existing.day}'
          : '',
    );
    final hint = isDaily
        ? '每天都生成一笔'
        : freq == 'weekly'
        ? '星期几（1-7，周一=1）'
        : freq == 'yearly'
        ? '月日（如 815）'
        : '每月第几天（1-31）';
    var auto = existing?.auto ?? true; // 新建规则默认开启
    final result = await showDialog<({int day, bool auto})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(hint),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isDaily)
                TextField(
                  controller: dayCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动生成'),
                subtitle: const Text('每次进入 App 自动补齐到期记录'),
                value: auto,
                onChanged: (v) => setLocal(() => auto = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop((
                day: isDaily ? 0 : int.tryParse(dayCtrl.text) ?? -1,
                auto: auto,
              )),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    dayCtrl.dispose();
    if (result == null || !mounted) return;
    if (result.day < 0) {
      messenger.showSnackBar(const SnackBar(content: Text('请输入有效的日期')));
      return;
    }
    try {
      await RecurrenceService(ref.read(databaseProvider)).setRecurrence(
        t.id,
        Recurrence(freq: freq, day: result.day, auto: result.auto),
      );
      messenger.showSnackBar(const SnackBar(content: Text('已设为周期')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _generateNext() async {
    final t = _brief!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await RecurrenceService(ref.read(databaseProvider)).generateNext(t.id);
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(accountsControllerProvider.notifier).load();
      messenger.showSnackBar(const SnackBar(content: Text('已生成下一笔')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _edit() async {
    final t = _brief!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final db = ref.read(databaseProvider);
      final row = await (db.select(
        db.transactions,
      )..where((q) => q.id.equals(t.id))).getSingleOrNull();
      if (!mounted) return;
      if (row == null) {
        messenger.showSnackBar(const SnackBar(content: Text('流水不存在')));
        return;
      }
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => TxEditScreen(tx: row)),
      );
      if (changed != true) return;
      await ref.read(transactionsControllerProvider.notifier).load();
      if (!mounted) return;
      final updated = ref
          .read(transactionsControllerProvider)
          .where((x) => x.id == t.id)
          .firstOrNull;
      if (updated != null) setState(() => _brief = updated);
      messenger.showSnackBar(const SnackBar(content: Text('已保存')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _delete() async {
    final t = _brief!;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除流水'),
        content: const Text('确定删除这笔流水？余额将自动回算。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await ref.read(transactionsControllerProvider.notifier).delete(t.id);
        messenger.showSnackBar(const SnackBar(content: Text('已删除')));
        if (mounted) nav.pop();
      } on StateError catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  static List<dynamic> _flattenCat(List<dynamic> nodes) {
    final result = <dynamic>[];
    for (final node in nodes) {
      result.add(node);
      result.addAll(_flattenCat(node.children ?? const []));
    }
    return result;
  }
}
