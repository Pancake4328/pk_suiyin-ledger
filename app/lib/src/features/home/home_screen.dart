import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../accounts/accounts_management_screen.dart';
import '../accounts/accounts_providers.dart';
import '../auth/auth_providers.dart';
import '../budgets/budget_progress_card.dart';
import '../budgets/budgets_controller.dart';
import '../budgets/budgets_management_screen.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../categories/management_tabs_screen.dart';
import '../goals/goal_progress_card.dart';
import '../goals/goals_controller.dart';
import '../goals/goals_providers.dart';
import '../journals/journals_management_screen.dart';
import '../journals/journals_providers.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/wipe_service.dart';
import '../transactions/search_screen.dart';
import '../transactions/tx_edit_dialog.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/attachment_store.dart';

/// 主页数据加载只触发一次，避免空态反复 reload 造成重建循环。
final _homeDataLoadedProvider = StateProvider<bool>((ref) => false);

const _typeChinese = {
  'expense': '支出',
  'income': '收入',
  'adjust': '调整',
};

IconData _typeIcon(String type) => switch (type) {
      'expense' => Icons.north_east,
      'income' => Icons.south_west,
      'transfer' || 'transfer_in' || 'transfer_out' => Icons.swap_horiz,
      _ => Icons.tune,
    };

const _accountTypes = {
  '现金': 'cash',
  '银行卡': 'savings',
  '信用卡': 'credit',
  '微信': 'wechat',
  '支付宝': 'alipay',
  '其他': 'other',
};

Color _typeColor(String type) => switch (type) {
      'expense' => Colors.red,
      'income' => Colors.green,
      _ => Colors.orange,
    };

/// 输入元（允许小数两位）→ 分；解析失败返回 null。
int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  void _ensureLoaded(WidgetRef ref) {
    if (ref.read(_homeDataLoadedProvider)) return;
    ref.read(_homeDataLoadedProvider.notifier).state = true;
    Future(() async {
      await ref.read(journalsControllerProvider.notifier).load();
      await ref.read(categoriesControllerProvider.notifier).ensureSeeded();
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      await ref.read(goalsControllerProvider.notifier).load();
      final backupDb = ref.read(databaseProvider);
      if (await AutoBackupService.isEnabled()) {
        await AutoBackupService(backupDb).runOnce();
      }
    });
  }

  void _openAccountDialog(BuildContext context) {
    // Builder 保证使用 HomeScreen 外层 context，SnackBar 悬挂在其 Scaffold 上。
    showDialog<void>(
      context: context,
      builder: (_) => const AddAccountDialog(),
    );
  }

  void _openTransactionDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => const AddTransactionDialog(),
    );
  }

  /// 近期流水点击查看详情（与搜索页一致：字段+附件+编辑/删除）。
  Future<void> _showTxDetail(
      BuildContext context, WidgetRef ref, int txId) async {
    const typeNames = {
      'expense': '支出',
      'income': '收入',
      'transfer': '转账',
      'adjust': '调账',
    };
    final db = ref.read(databaseProvider);
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (tx == null || !context.mounted) return;
    final categoryMap = <int, CategoryNode>{
      for (final node in ref.read(categoriesControllerProvider)) ..._flatten(node),
    };
    final tagRefs = await (db.select(db.txTags)
          ..where((t) => t.txId.equals(txId)))
        .get();
    final tagNames = <String>[];
    for (final r in tagRefs) {
      final tag =
          await (db.select(db.tags)..where((t) => t.id.equals(r.tagId)))
              .getSingleOrNull();
      if (tag != null) tagNames.add(tag.name);
    }
    final account = ref
        .read(accountsControllerProvider)
        .where((a) => a.id == tx.accountId)
        .firstOrNull;
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(typeNames[tx.type] ?? tx.type),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _amountText(tx.type, tx.amount),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (categoryMap[tx.categoryId] != null)
              Text('分类：${categoryMap[tx.categoryId]!.category.name}'),
            if (account != null) Text('账户：${account.name}'),
            if (tagNames.isNotEmpty) Text('标签：${tagNames.join('、')}'),
            Text('时间：${DateFormat('yyyy-MM-dd HH:mm').format(tx.datetime)}'),
            if (tx.note.isNotEmpty) Text('备注：${tx.note}'),
            const SizedBox(height: 8),
            FutureBuilder<List<AttachmentData>>(
              future: AttachmentStore(ref.read(databaseProvider))
                  .listForTxWithBytes(txId),
              builder: (context, snapshot) {
                final list = snapshot.data ?? const [];
                if (list.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('附件：'),
                    const SizedBox(height: 4),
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
                                errorBuilder: (_, _, _) => const SizedBox(
                                    width: 72, height: 72),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(context);
              final ok = await showDialog<bool>(
                context: ctx,
                builder: (c) => AlertDialog(
                  title: const Text('删除流水'),
                  content: const Text('确定删除这笔流水？余额将自动回算。'),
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
                nav.pop(); // 关详情
                try {
                  await ref.read(transactionsControllerProvider.notifier).delete(txId);
                  messenger.showSnackBar(
                      const SnackBar(content: Text('流水已删除')));
                } on StateError catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('删除'),
          ),
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => TxEditDialog(tx: tx),
            ),
            child: const Text('编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    if (authState.isLoggedIn) {
      _ensureLoaded(ref);
    }
    ref.listen(authControllerProvider, (prev, next) {
      if (!next.isLoggedIn) {
        ref.read(_homeDataLoadedProvider.notifier).state = false;
      }
    });

    final journals = ref.watch(journalsControllerProvider);
    final accounts = ref.watch(accountsControllerProvider);
    final transactions = ref.watch(transactionsControllerProvider);
    final categoryNodes = ref.watch(categoriesControllerProvider);
    final budgets = ref.watch(budgetsControllerProvider);
    final goals = ref.watch(goalsControllerProvider);
    final db = ref.read(databaseProvider);

    final journalCtrl =
        ref.read(journalsControllerProvider.notifier);
    final journalName = journals.isEmpty
        ? '记账'
        : (journals.firstWhere(
            (j) => j.id == journalCtrl.currentJournalId,
            orElse: () => journals.first,
          )).name;

    final totalAssets = accounts.fold<int>(0, (sum, a) => sum + a.balance);

    final allCategories = <int, CategoryNode>{
      for (final node in categoryNodes) ..._flatten(node),
    };
    String categoryName(int? categoryId, String type) {
      final node = categoryId == null ? null : allCategories[categoryId];
      return node?.category.name ?? _typeChinese[type] ?? type;
    }

    final recent = transactions.length <= 8
        ? transactions
        : transactions.sublist(0, 8);

    final monthBudgets =
        budgets.where((b) => b.period == BudgetPeriod.month).toList();

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const JournalsManagementScreen(),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.book, size: 20),
              const SizedBox(width: 4),
              Text(journalName),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: '搜索',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SearchScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: '分类/标签',
            icon: const Icon(Icons.category),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ManagementTabsScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: '报表',
            icon: const Icon(Icons.insert_chart),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReportsScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: '登出',
            icon: const Icon(Icons.logout),
            onPressed: () =>
                ref.read(authControllerProvider.notifier).logout(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('总资产',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    formatFen(totalAssets),
                    style: Theme.of(context)
                        .textTheme
                        .headlineMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('账户', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              IconButton(
                tooltip: '账户管理',
                icon: const Icon(Icons.manage_accounts),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountsManagementScreen(),
                  ),
                ),
              ),
              IconButton(
                tooltip: '新建账户',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _openAccountDialog(context),
              ),
            ],
          ),
          if (accounts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('还没有账户，点右下角+新建')),
            )
          else
            ...accounts.map(
              (a) => ListTile(
                leading: StoredIcon(a.icon,
                    size: 24, fallback: AppIcons.fallbackAccount),
                title: Text(a.name),
                trailing: Text(
                  formatFen(a.balance),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          const Divider(),
          Row(
            children: [
              Text('本月预算', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              IconButton(
                tooltip: '预算管理',
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BudgetsManagementScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (monthBudgets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('暂无预算'),
                  Text(
                    '可设置月/季/年预算来跟踪支出进度',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            )
          else
            ...monthBudgets.map(
              (b) => FutureBuilder<int>(
                future: BudgetsController.spentThisPeriod(
                  db,
                  journalId: b.journalId,
                  categoryIds: b.categoryIds,
                  period: b.period,
                  periodStart: b.periodStart,
                ),
                builder: (context, snapshot) => BudgetProgressCard(
                  budget: b,
                  spent: snapshot.data ?? 0,
                ),
              ),
            ),
          const Divider(),
          Row(
            children: [
              Text('存钱目标', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 4),
          if (goals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: FilledButton.tonalIcon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => GoalCreateDialog(),
                ),
                icon: const Icon(Icons.add),
                label: const Text('新建目标'),
              ),
            )
          else
            ...goals.map(
              (g) => FutureBuilder<int>(
                future: GoalsController.progress(
                  db,
                  g.id,
                  journalId: g.journalId,
                  accountId: g.accountId,
                ),
                builder: (context, snapshot) => GoalProgressCard(
                  goal: g,
                  progress: snapshot.data ?? 0,
                ),
              ),
            ),
          const Divider(),
          Row(
            children: [
              Text('近期流水', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 4),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('暂无流水')),
            )
          else
            ...recent.map(
              (t) => ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: allCategories[t.categoryId] != null
                      ? StoredIcon(
                          allCategories[t.categoryId]!.category.icon,
                          size: 20,
                          fallback: AppIcons.fallbackCategory,
                        )
                      : Icon(
                          _typeIcon(t.type),
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                ),
                title: Text(categoryName(t.categoryId, t.type)),
                subtitle: Text(
                    DateFormat('yyyy-MM-dd HH:mm').format(t.datetime)),
                trailing: Text(
                  _amountText(t.type, t.amount),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _typeColor(t.type),
                  ),
                ),
                onTap: () => _showTxDetail(context, ref, t.id),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => accounts.isEmpty
            ? _openAccountDialog(context)
            : _openTransactionDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('记一笔'),
      ),
    );
  }

  static Map<int, CategoryNode> _flatten(CategoryNode node) {
    final map = <int, CategoryNode>{node.category.id: node};
    for (final child in node.children) {
      map.addAll(_flatten(child));
    }
    return map;
  }

  static String _amountText(String type, int amount) {
    if (type == 'adjust') {
      final sign = amount >= 0 ? '+' : '-';
      return sign + formatFen(amount.abs());
    }
    final sign = type == 'expense' ? '-' : '+';
    return sign + formatFen(amount);
  }
}

/// 记账对话框：金额（元）/类型/账户/分类/备注/附件。
class AddTransactionDialog extends ConsumerStatefulWidget {
  const AddTransactionDialog({super.key});

  @override
  ConsumerState<AddTransactionDialog> createState() =>
      _AddTransactionDialogState();
}

class _AddTransactionDialogState extends ConsumerState<AddTransactionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _type = 'expense';
  int? _accountId;
  int? _categoryId;
  bool _submitting = false;
  final _selectedTagIds = <int>{};
  DateTime _selectedDate = DateTime.now();
  final _pendingAttachments = <AttachmentData>[];
  AttachmentStore? _attachmentStore;
  bool _picking = false;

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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      _showMessage('当前没有账本');
      return;
    }
    final accountId = _accountId;
    final categoryId = _categoryId;
    if (accountId == null || categoryId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _submitting = true);
    try {
      final tx = await ref.read(transactionsControllerProvider.notifier).add(
            journalId: journalId,
            accountId: accountId,
            type: _type,
            amount: _parseYuanToFen(_amountCtrl.text) ?? 0,
            categoryId: categoryId,
            datetime: _selectedDate,
            note: _noteCtrl.text.trim(),
            tagIds:
                _selectedTagIds.isEmpty ? null : _selectedTagIds.toList(),
          );
      for (final att in _pendingAttachments) {
        await _attachmentStore!.attachToTx(att.id, tx.id);
      }
      // 记账后余额已在库中重算：显式重载账户、流水与预算，主页总资产/近期流水/预算进度立即刷新。
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).load();
      await ref.read(budgetsControllerProvider.notifier).load();
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('记账成功')));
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

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final activeAccounts = accounts.where((a) => a.active).toList();
    final categories = _categoriesOf(_type);

    return AlertDialog(
      title: const Text('记一笔'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true),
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
              : const Text('确认'),
        ),
      ],
    );
  }
}

/// 新建账户对话框：名称/类型/初始余额（元）。
class AddAccountDialog extends ConsumerStatefulWidget {
  const AddAccountDialog({super.key});

  @override
  ConsumerState<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends ConsumerState<AddAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  String _type = 'cash';
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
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
    setState(() => _submitting = true);
    try {
      await ref.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: _nameCtrl.text.trim(),
            type: _type,
initialBalance:
                _balanceCtrl.text.trim().isEmpty ? 0 : _parseYuanToFen(_balanceCtrl.text) ?? 0,
              );
      // 重载账户列表，主页账户列表/总资产立即显示新账户。
      await ref.read(accountsControllerProvider.notifier).load();
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('账户已创建')));
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('创建失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建账户'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: '名称',
                border: OutlineInputBorder(),
              ),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? '请输入名称' : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: '类型',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final entry in _accountTypes.entries)
                  DropdownMenuItem(value: entry.value, child: Text(entry.key)),
              ],
              onChanged: (value) => setState(() => _type = value ?? 'cash'),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _balanceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true),
              decoration: const InputDecoration(
                labelText: '初始余额（元，可为空）',
                border: OutlineInputBorder(),
              ),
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
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('确认'),
        ),
      ],
    );
  }
}

/// 新建存钱目标对话框（名称/金额/图标；账户与期限可选，暂不提供）。
class GoalCreateDialog extends ConsumerStatefulWidget {
  const GoalCreateDialog({super.key});

  @override
  ConsumerState<GoalCreateDialog> createState() => _GoalCreateDialogState();
}

class _GoalCreateDialogState extends ConsumerState<GoalCreateDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  String? _pickedIcon;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _amountCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('请输入目标名称')));
      return;
    }
    final amountYuan = double.tryParse(_amountCtrl.text.trim());
    if (amountYuan == null || amountYuan <= 0) {
      messenger.showSnackBar(const SnackBar(content: Text('请输入正确的目标金额')));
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
            name: name,
            targetAmount: (amountYuan * 100).round(),
            icon: _pickedIcon ?? 'material:category',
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
    return AlertDialog(
      title: const Text('新建目标'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                  labelText: '名称', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: '目标金额（元）', border: OutlineInputBorder()),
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