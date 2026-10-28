import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../accounts/accounts_providers.dart';
import '../transactions/recurrence_service.dart';
import '../transactions/tx_detail_screen.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';

/// 周期规则二级页（三十三期 F1）：只加载**该规则**的生成记录，按需分页。
///
/// 进入时不查全量明细：首屏只取一页（[_pageSize] 条），滚动到底部再取下一页；
/// 顶部统计（条数 + 合计金额）走聚合查询。避免单规则流水很多时同样卡顿。
class RecurrenceGeneratedScreen extends ConsumerStatefulWidget {
  const RecurrenceGeneratedScreen({super.key, required this.view});

  /// 父页（周期管理）已聚合好的规则视图：提供源流水/规则与初始统计。
  final RecurrenceRuleView view;

  @override
  ConsumerState<RecurrenceGeneratedScreen> createState() =>
      _RecurrenceGeneratedScreenState();
}

class _RecurrenceGeneratedScreenState
    extends ConsumerState<RecurrenceGeneratedScreen> {
  static const _pageSize = 50;

  static const _freqLabels = {
    'daily': '每天',
    'weekly': '每周',
    'monthly': '每月',
    'yearly': '每年',
  };

  final _scroll = ScrollController();
  final List<Transaction> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  late int _count;
  late int _total;
  Map<int, Category> _categories = {};
  Map<int, String> _accountNames = {};

  RecurrenceService get _service =>
      RecurrenceService(ref.read(databaseProvider));

  @override
  void initState() {
    super.initState();
    _count = widget.view.generatedCount;
    _total = widget.view.generatedTotal;
    _scroll.addListener(_onScroll);
    _init();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final db = ref.read(databaseProvider);
    final cats = await db.select(db.categories).get();
    final accounts = await db.select(db.accounts).get();
    final stats = await _service.generatedStats(widget.view.source.id);
    if (!mounted) return;
    setState(() {
      _categories = {for (final c in cats) c.id: c};
      _accountNames = {for (final a in accounts) a.id: a.name};
      _count = stats.count;
      _total = stats.total;
    });
    await _reload();
  }

  /// 重新加载首屏（下拉刷新 / 删除后）。
  Future<void> _reload() async {
    if (mounted) setState(() => _loading = true);
    final page = await _service.listGeneratedPage(
      widget.view.source.id,
      limit: _pageSize,
      offset: 0,
    );
    if (!mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(page);
      _hasMore = page.length == _pageSize;
      _loading = false;
    });
  }

  /// 删除/编辑明细后：统计与首屏一起刷新。
  Future<void> _refreshAfterMutation() async {
    final stats = await _service.generatedStats(widget.view.source.id);
    if (!mounted) return;
    setState(() {
      _count = stats.count;
      _total = stats.total;
    });
    await _reload();
  }

  void _onScroll() {
    if (_loading || _loadingMore || !_hasMore) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 240) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final page = await _service.listGeneratedPage(
      widget.view.source.id,
      limit: _pageSize,
      offset: _items.length,
    );
    if (!mounted) return;
    setState(() {
      _items.addAll(page);
      _hasMore = page.length == _pageSize;
      _loadingMore = false;
    });
  }

  String _title(Transaction t) {
    final cat = _categories[t.categoryId];
    if (cat != null && cat.name.isNotEmpty) return cat.name;
    if (t.note.isNotEmpty) return t.note;
    return '周期记账';
  }

  String _amountText(Transaction t) {
    final sign = (t.type == 'expense' ||
            t.type == 'transfer_out' ||
            t.type == 'adjust')
        ? '-'
        : '+';
    return '$sign${formatFen(t.amount)}';
  }

  /// 合计金额文本：方向沿用源流水类型（与明细行金额同一口径）。
  String _totalText(String type) {
    final sign = (type == 'expense' ||
            type == 'transfer_out' ||
            type == 'adjust')
        ? '-'
        : '+';
    return '$sign${formatFen(_total.abs())}';
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.view.source;
    final rule = widget.view.rule;
    final totalColor = AppTokens.colorForTxType(
      source.type,
      amountSign: _total < 0 ? -1 : 1,
    );
    return Scaffold(
      appBar: AppBar(title: Text(_title(source))),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.gapPage,
                  4,
                  AppTokens.gapPage,
                  24,
                ),
                children: [
                  SectionCard(
                    title: _title(source),
                    subtitle: '${_freqLabels[rule.freq] ?? rule.freq}'
                        ' · 账户：${_accountNames[source.accountId] ?? '未知账户'}',
                    child: MetricGrid(
                      columns: 2,
                      centered: true,
                      showDots: false,
                      items: [
                        MetricItem(label: '生成条数', value: '$_count'),
                        MetricItem(
                          label: '合计金额',
                          value: _totalText(source.type),
                          valueColor: totalColor,
                        ),
                      ],
                    ),
                  ),
                  if (_items.isEmpty)
                    const SectionCard(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: '暂无生成记录',
                        message: '该周期规则还没有生成过流水',
                      ),
                    )
                  else
                    SoftGroupCard(
                      children: [for (final t in _items) _tile(t)],
                    ),
                  _footer(),
                ],
              ),
      ),
    );
  }

  Widget _tile(Transaction t) {
    return SoftListTile(
      dense: true,
      title: DateFormat('yyyy-MM-dd').format(t.datetime),
      subtitle: _accountNames[t.accountId] ?? '未知账户',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AmountText(
            _amountText(t),
            size: AmountSize.body,
            color: AppTokens.colorForTxType(
              t.type,
              amountSign: t.amount.sign,
            ),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => _delete(t),
          ),
        ],
      ),
      onTap: () => _openDetail(t),
    );
  }

  Widget _footer() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_items.isNotEmpty && !_hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            '已加载全部',
            style: TextStyle(
              fontSize: AppTokens.fontTileSubtitle,
              color: AppTokens.textTertiary,
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  Future<void> _openDetail(Transaction t) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TxDetailScreen(brief: TransactionBrief.fromTransaction(t)),
      ),
    );
    await _refreshAfterMutation();
  }

  Future<void> _delete(Transaction t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除生成记录'),
        content: const Text('确定删除这条自动生成的记录？余额将自动回算。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteGenerated(t.id);
      await ref.read(accountsControllerProvider.notifier).load();
      await ref.read(transactionsControllerProvider.notifier).loadInitial();
      await _refreshAfterMutation();
      if (mounted) showAppToast(context, '已删除');
    } on StateError catch (e) {
      if (mounted) showAppToast(context, e.message);
    }
  }
}
