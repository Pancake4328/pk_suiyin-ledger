import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/transaction_search.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_button.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../shared/ui/tag_pill.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import 'attachment_store.dart';
import 'transactions_providers.dart';
import 'tx_edit_dialog.dart';

const _typeChinese = {
  'expense': '支出',
  'income': '收入',
  'adjust': '调账',
  'transfer': '转账',
};

IconData _typeIcon(String type) => switch (type) {
      'expense' => Icons.north_east,
      'income' => Icons.south_west,
      'transfer' => Icons.swap_horiz,
      _ => Icons.tune,
    };

Color _typeColor(String type) => switch (type) {
      'expense' => Colors.red,
      'income' => Colors.green,
      'adjust' => Colors.orange,
      'transfer' => Colors.blue,
      _ => Colors.grey,
    };

/// 输入元（允许小数两位）→ 分；解析失败返回 null。
int? _parseYuanToFen(String text) {
  final value = double.tryParse(text.trim());
  if (value == null) return null;
  return (value * 100).round();
}

/// 流水搜索页：关键字 300ms 防抖 + 多条件筛选，结果按时间倒序。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _keywordCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _maxCtrl = TextEditingController();
  Timer? _debounce;
  DateTime? _start;
  DateTime? _end;
  int? _minAmount;
  int? _maxAmount;
  int? _accountId;
  int? _categoryId;
  int? _tagId;
  String? _type;
  bool _expanded = false;
  bool _loading = false;
  List<SearchResultRow> _results = const [];
  final _scrollController = ScrollController();
  int _loadedCount = 0;
  static const _pageSize = 50;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _debounce?.cancel();
    _keywordCtrl.dispose();
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200 &&
        _results.length > _loadedCount) {
      setState(() => _loadedCount += _pageSize);
    }
  }

  SearchCriteria get _criteria => SearchCriteria(
        keyword: _keywordCtrl.text,
        start: _start,
        end: _end,
        minAmount: _minAmount,
        maxAmount: _maxAmount,
        accountId: _accountId,
        journalId:
            ref.read(journalsControllerProvider.notifier).currentJournalId,
        categoryId: _categoryId,
        tagId: _tagId,
        type: _type,
      );

  void _scheduleSearch() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _runSearch);
  }

  Future<void> _runSearch() async {
    final db = ref.read(databaseProvider);
    final criteria = _criteria;
    setState(() => _loading = true);
    final results = await TransactionSearch.search(db, criteria);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _results = results;
      _loadedCount = _pageSize;
    });
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
      initialDateRange: _start != null && _end != null
          ? DateTimeRange(start: _start!, end: _end!)
          : null,
    );
    if (range == null) return;
    setState(() {
      _start = DateTime(range.start.year, range.start.month, range.start.day);
      _end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59);
    });
    _runSearch();
  }

  void _clearFilters() {
    _keywordCtrl.clear();
    _minCtrl.clear();
    _maxCtrl.clear();
    setState(() {
      _start = null;
      _end = null;
      _minAmount = null;
      _maxAmount = null;
      _accountId = null;
      _categoryId = null;
      _tagId = null;
      _type = null;
    });
    _runSearch();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final categoryNodes = ref.watch(categoriesControllerProvider);
    final tags = ref.watch(tagsControllerProvider);
    final categories = [
      for (final node in categoryNodes) ..._flatten(node),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索流水'),
        actions: [
          IconBubbleButton(
            icon: Icons.filter_alt_off,
            tooltip: '清除筛选',
            onTap: _clearFilters,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _keywordCtrl,
              autofocus: true,
              onChanged: (_) {
                setState(() {});
                _scheduleSearch();
              },
              decoration: InputDecoration(
                hintText: '搜索备注 / 分类 / 标签',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _keywordCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _keywordCtrl.clear();
                          setState(() {});
                          _runSearch();
                        },
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SoftButton(
                    label: '时间：$_dateLabel',
                    icon: Icons.date_range,
                    variant: SoftButtonVariant.secondary,
                    expand: true,
                    onPressed: _pickDateRange,
                  ),
                ),
                const SizedBox(width: 8),
                SoftButton(
                  label: '更多筛选',
                  icon: _expanded ? Icons.expand_less : Icons.expand_more,
                  variant: SoftButtonVariant.ghost,
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ],
            ),
            if (_expanded) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _minCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      onSubmitted: (_) {
                        setState(() {
                          _minAmount = _parseYuanToFen(_minCtrl.text);
                        });
                        _runSearch();
                      },
                      decoration: const InputDecoration(
                        labelText: '金额下限（元）',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _maxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      onSubmitted: (_) {
                        setState(() {
                          _maxAmount = _parseYuanToFen(_maxCtrl.text);
                        });
                        _runSearch();
                      },
                      decoration: const InputDecoration(
                        labelText: '金额上限（元）',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _FilterDropdown<int>(
                label: '账户',
                value: accounts.any((a) => a.id == _accountId)
                    ? _accountId
                    : null,
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('全部')),
                  for (final a in accounts)
                    DropdownMenuItem<int?>(value: a.id, child: Text(a.name)),
                ],
                onChanged: (value) {
                  setState(() => _accountId = value);
                  _runSearch();
                },
              ),
              const SizedBox(height: 8),
              _FilterDropdown<int>(
                label: '分类',
                value: _categoryId,
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('全部')),
                  for (final c in categories)
                    DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
                ],
                onChanged: (value) {
                  setState(() => _categoryId = value);
                  _runSearch();
                },
              ),
              const SizedBox(height: 8),
              _FilterDropdown<int>(
                label: '标签',
                value: _tagId,
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('全部')),
                  for (final t in tags)
                    DropdownMenuItem<int?>(value: t.id, child: Text(t.name)),
                ],
                onChanged: (value) {
                  setState(() => _tagId = value);
                  _runSearch();
                },
              ),
              const SizedBox(height: 8),
              _FilterDropdown<String>(
                label: '类型',
                value: _type,
                items: const [
                  DropdownMenuItem<String?>(value: null, child: Text('全部')),
                  DropdownMenuItem<String?>(
                      value: 'expense', child: Text('支出')),
                  DropdownMenuItem<String?>(value: 'income', child: Text('收入')),
                  DropdownMenuItem<String?>(
                      value: 'adjust', child: Text('调账')),
                  DropdownMenuItem<String?>(
                      value: 'transfer', child: Text('转账')),
                ],
                onChanged: (value) {
                  setState(() => _type = value);
                  _runSearch();
                },
              ),
            ],
            const SizedBox(height: 8),
            const Divider(),
            Expanded(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      ),
                    )
                  : _results.isEmpty
                      ? const EmptyState(
                          icon: Icons.search_off,
                          title: '未找到匹配流水',
                        )
                      : ListView(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
                          children: [
                            SoftGroupCard(
                              margin: const EdgeInsets.only(bottom: 12),
                              children: [
                                for (var i = 0;
                                    i < _loadedCount && i < _results.length;
                                    i++)
                                  _resultTile(_results[i]),
                              ],
                            ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultTile(SearchResultRow row) {
    return SoftListTile(
      leading: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 40),
        child: Icon(
          _typeIcon(row.type),
          size: 20,
          color: _typeColor(row.type),
        ),
      ),
      title: row.categoryName ?? _typeChinese[row.type] ?? row.type,
      subtitle: _formatDateTime(row.datetime),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _amountText(row.type, row.amount),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: _typeColor(row.type),
            ),
          ),
          if (row.tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                for (final t in row.tags) TagPill(label: t, dense: true),
              ],
            ),
          ],
        ],
      ),
      onTap: () => _showDetail(row),
    );
  }

  String get _dateLabel {
    if (_start == null && _end == null) return '不限';
    final s =
        _start == null ? '…' : DateFormat('yyyy-MM-dd').format(_start!);
    final e = _end == null ? '…' : DateFormat('yyyy-MM-dd').format(_end!);
    return '$s ~ $e';
  }

  Future<void> _showDetail(SearchResultRow row) async {
    final db = ref.read(databaseProvider);
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(row.id)))
        .getSingleOrNull();
    if (tx == null || !mounted) return;
    final tagRefs = await (db.select(db.txTags)
          ..where((t) => t.txId.equals(row.id)))
        .get();
    final tagNames = <String>[];
    for (final ref in tagRefs) {
      final tag =
          await (db.select(db.tags)..where((t) => t.id.equals(ref.tagId)))
              .getSingleOrNull();
      if (tag != null) tagNames.add(tag.name);
    }
    final account = ref
        .read(accountsControllerProvider)
        .where((a) => a.id == tx.accountId)
        .firstOrNull;
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_typeChinese[tx.type] ?? tx.type),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _amountText(tx.type, tx.amount),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: _typeColor(tx.type),
              ),
            ),
            const SizedBox(height: 8),
            if (row.categoryName != null) Text('分类：${row.categoryName}'),
            if (account != null) Text('账户：${account.name}'),
            if (tagNames.isNotEmpty) Text('标签：${tagNames.join('、')}'),
            Text('时间：${_formatDateTime(tx.datetime)}'),
            if (tx.note.isNotEmpty) Text('备注：${tx.note}'),
            const SizedBox(height: 8),
            FutureBuilder<List<AttachmentData>>(
              future: AttachmentStore(ref.read(databaseProvider))
                  .listForTxWithBytes(row.id),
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
                  await ref.read(transactionsControllerProvider.notifier).delete(row.id);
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

  static List<Category> _flatten(CategoryNode node) => [
        node.category,
        ...node.children.expand(_flatten),
      ];

  static String _formatDateTime(DateTime dt) =>
      DateFormat('yyyy-MM-dd HH:mm').format(dt);

  static String _amountText(String type, int amount) {
    if (type == 'adjust' || type == 'transfer') {
      final sign = amount >= 0 ? '+' : '-';
      return sign + formatFen(amount.abs());
    }
    final sign = type == 'expense' ? '-' : '+';
    return sign + formatFen(amount);
  }
}

/// 统一筛选下拉：可空值表示「全部」。
class _FilterDropdown<T> extends StatelessWidget {
  const _FilterDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final List<DropdownMenuItem<T?>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T?>(
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      items: items,
      onChanged: onChanged,
    );
  }
}
