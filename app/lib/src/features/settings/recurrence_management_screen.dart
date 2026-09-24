import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../shared/ui/tag_pill.dart';
import '../accounts/accounts_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/recurrence.dart';
import '../transactions/recurrence_service.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/tx_detail_screen.dart';

/// 周期管理页（十四期 F2）：两级「规则 → 生成记录」+ 启停/改周期/删除规则/删除生成记录。
class RecurrenceManagementScreen extends ConsumerStatefulWidget {
  const RecurrenceManagementScreen({super.key});

  @override
  ConsumerState<RecurrenceManagementScreen> createState() =>
      _RecurrenceManagementScreenState();
}

class _RecurrenceManagementScreenState
    extends ConsumerState<RecurrenceManagementScreen> {
  static const _freqLabels = {
    'daily': '每天',
    'weekly': '每周',
    'monthly': '每月',
    'yearly': '每年',
  };

  bool _loading = true;
  bool _generatingAll = false;
  final Set<int> _generatingRules = {};
  List<RecurrenceRuleView> _rules = const [];
  final Map<int, List<Transaction>> _generated = {};
  final Set<int> _expanded = {};
  Map<int, Category> _categories = {};
  Map<int, String> _accountNames = {};

  RecurrenceService get _service =>
      RecurrenceService(ref.read(databaseProvider));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    final service = RecurrenceService(db);
    final rules = await service.listRules(journalId: journalId);
    final generated = <int, List<Transaction>>{};
    for (final r in rules) {
      generated[r.source.id] = await service.listGenerated(r.source.id);
    }
    final cats = await db.select(db.categories).get();
    final accounts = await db.select(db.accounts).get();
    if (!mounted) return;
    setState(() {
      _rules = rules;
      _generated
        ..clear()
        ..addAll(generated);
      _categories = {for (final c in cats) c.id: c};
      _accountNames = {for (final a in accounts) a.id: a.name};
      _loading = false;
    });
  }

  /// 操作成功后刷新全局流水/余额，并重载本页数据。
  Future<void> _refresh() async {
    await ref.read(transactionsControllerProvider.notifier).load();
    await ref.read(accountsControllerProvider.notifier).load();
    await _load();
  }

  /// 行内「立即生成」：只补到期未生成的期次（幂等不重复），并即时刷新。
  /// 生成期间该规则按钮进入 loading 且禁止重复点击。
  Future<void> _generateOne(RecurrenceRuleView r) async {
    final id = r.source.id;
    if (_generatingRules.contains(id)) return;
    setState(() => _generatingRules.add(id));
    try {
      final outcome = await _service.generateForRule(id);
      if (outcome.disabled) {
        if (mounted) { showAppToast(context, '规则已停用，未生成'); }
        return;
      }
      if (outcome.blockedReason != null) {
        if (mounted) { showAppToast(context, outcome.blockedReason!); }
        return;
      }
      if (outcome.generated > 0) {
        await _refresh();
        if (mounted) { showAppToast(context, '已生成 ${outcome.generated} 条'); }
      } else {
        if (mounted) { showAppToast(context, '已是最新，无需生成'); }
      }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } finally {
      if (mounted) setState(() => _generatingRules.remove(id));
    }
  }

  /// 顶部「全部生成到期的规则」：对当前账本全部规则跑同一逻辑，给出摘要。
  /// 生成期间按钮进入 loading 且禁止重复点击。
  Future<void> _generateAll() async {
    if (_generatingAll) return;
    setState(() => _generatingAll = true);
    try {
      final journalId =
          ref.read(journalsControllerProvider.notifier).currentJournalId;
      final summary = await _service.generateAllDue(journalId: journalId);
      if (summary.created > 0) {
        await _refresh();
      }
      if (!mounted) return;
      final parts = <String>['共生成 ${summary.created} 条'];
      if (summary.unchanged > 0) parts.add('${summary.unchanged} 条已最新');
      if (summary.disabled > 0) parts.add('${summary.disabled} 条已停用');
      if (summary.errors.isNotEmpty) parts.add('${summary.errors.length} 条失败');
      var text = parts.join('，');
      if (summary.errors.isNotEmpty) {
        text += '：${summary.errors.join('；')}';
      }
      showAppToast(context, text);
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    } finally {
      if (mounted) setState(() => _generatingAll = false);
    }
  }

  String _freqLabel(String freq) => _freqLabels[freq] ?? freq;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('周期管理')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.gapPage,
            4,
            AppTokens.gapPage,
            24,
          ),
          children: [
            if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_rules.isEmpty)
            const SectionCard(
              child: EmptyState(
                icon: Icons.repeat,
                title: '暂无周期规则',
                message: '在账单或流水详情中设置「重复」后，会在这里集中管理',
              ),
            )
          else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed:
                    (_rules.isEmpty || _generatingAll) ? null : _generateAll,
                icon: _generatingAll
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.playlist_play),
                label: Text(_generatingAll ? '生成中…' : '全部生成到期的规则'),
              ),
            ),
            const SizedBox(height: 10),
            _overviewCard(),
            for (final r in _rules) _ruleCard(r),
          ],
        ],
        ),
      ),
    );
  }

  Widget _overviewCard() {
    final autoCount =
        _rules.where((r) => r.rule.auto && r.rule.enabled).length;
    final disabled = _rules.where((r) => !r.rule.enabled).length;
    return SectionCard(
      child: MetricGrid(
        columns: 3,
        centered: true,
        showDots: false,
        items: [
          MetricItem(label: '规则总数', value: '${_rules.length}'),
          MetricItem(label: '已开启自动生成', value: '$autoCount'),
          MetricItem(label: '已停用', value: '$disabled'),
        ],
      ),
    );
  }

  Widget _ruleCard(RecurrenceRuleView r) {
    final t = r.source;
    final generating = _generatingRules.contains(t.id);
    final cat = _categories[t.categoryId];
    final generated = _generated[t.id] ?? const <Transaction>[];
    final expanded = _expanded.contains(t.id);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _openDetail(t),
            child: Row(
              children: [
                StoredIcon(cat?.icon,
                    size: 24, fallback: AppIcons.fallbackCategory),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _title(t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppTokens.fontTileTitle,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                ),
                AmountText(
                  _amountText(t),
                  color: AppTokens.colorForTxType(
                    t.type,
                    amountSign: t.amount.sign,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TagPill(label: _freqLabel(r.rule.freq), dense: true),
              if (r.rule.auto)
                TagPill(
                  label: '自动生成',
                  dense: true,
                  selected: r.rule.enabled,
                ),
              if (!r.rule.enabled) const TagPill(label: '已停用', dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            r.rule.enabled && r.nextDate != null
                ? '下次生成：${DateFormat('yyyy-MM-dd').format(r.nextDate!)}'
                : '已停用',
            style: const TextStyle(
              fontSize: AppTokens.fontTileSubtitle,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: (r.rule.enabled && !generating)
                    ? () => _generateOne(r)
                    : null,
                icon: generating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow, size: 18),
                label: Text(generating ? '生成中…' : '立即生成'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.generatedCount == 0 ? '尚未生成，可点此生成' : '',
                  style: const TextStyle(
                    fontSize: AppTokens.fontTileSubtitle,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Switch(value: r.rule.enabled, onChanged: (v) => _toggle(r, v)),
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() {
                    if (expanded) {
                      _expanded.remove(t.id);
                    } else {
                      _expanded.add(t.id);
                    }
                  }),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('生成记录 ${r.generatedCount} 条'),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '更多操作',
                onSelected: (v) {
                  if (v == 'edit') _editRule(r);
                  if (v == 'delete') _deleteRule(r);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('修改周期')),
                  PopupMenuItem(value: 'delete', child: Text('删除规则')),
                ],
              ),
            ],
          ),
          if (expanded) ...[
            const Divider(height: 20, color: AppTokens.hairline),
            if (generated.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '暂无生成记录',
                  style: TextStyle(
                    fontSize: AppTokens.fontTileSubtitle,
                    color: AppTokens.textTertiary,
                  ),
                ),
              )
            else
              for (final g in generated)
                SoftListTile(
                  dense: true,
                  title: DateFormat('yyyy-MM-dd').format(g.datetime),
                  subtitle: _accountNames[g.accountId] ?? '未知账户',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AmountText(
                        _amountText(g),
                        size: AmountSize.body,
                        color: AppTokens.colorForTxType(
                          g.type,
                          amountSign: g.amount.sign,
                        ),
                      ),
                      IconButton(
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => _deleteGenerated(g),
                      ),
                    ],
                  ),
                  onTap: () => _openDetail(g),
                ),
          ],
        ],
      ),
    );
  }

  Future<void> _openDetail(Transaction t) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TxDetailScreen(brief: TransactionBrief.fromTransaction(t)),
      ),
    );
    await _refresh();
  }

  Future<void> _toggle(RecurrenceRuleView r, bool enabled) async {
    try {
      await _service.setEnabled(r.source.id, enabled);
      await _refresh();
      if (mounted) { showAppToast(context, enabled ? '已启用' : '已停用'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    }
  }

  Future<void> _deleteGenerated(Transaction t) async {
    final ok = await _confirm(
      title: '删除生成记录',
      message: '确定删除这条自动生成的记录？余额将自动回算。',
      confirmLabel: '删除',
    );
    if (ok != true) return;
    try {
      await _service.deleteGenerated(t.id);
      await _refresh();
      if (mounted) { showAppToast(context, '已删除'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    }
  }

  Future<void> _deleteRule(RecurrenceRuleView r) async {
    final ok = await _confirm(
      title: '删除规则',
      message: '仅删除周期规则，保留该流水。确定删除？',
      confirmLabel: '删除',
    );
    if (ok != true) return;
    try {
      await _service.setRecurrence(r.source.id, null);
      await _refresh();
      if (mounted) { showAppToast(context, '规则已删除'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    }
  }

  Future<void> _editRule(RecurrenceRuleView r) async {
    var freq = r.rule.freq;
    var day = r.rule.day;
    var auto = r.rule.auto;
    final dayCtrl = TextEditingController(text: freq == 'daily' ? '' : '$day');
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isDaily = freq == 'daily';
          return AlertDialog(
            title: const Text('修改周期'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in const [
                      'daily',
                      'weekly',
                      'monthly',
                      'yearly',
                    ])
                      ChoiceChip(
                        label: Text(_freqLabel(f)),
                        selected: freq == f,
                        onSelected: (_) => setLocal(() {
                          freq = f;
                          day = _defaultDay(f);
                          dayCtrl.text = f == 'daily' ? '' : '$day';
                        }),
                      ),
                  ],
                ),
                if (!isDaily) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: dayCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: _dayHint(freq)),
                  ),
                ],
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
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final newDay =
                      isDaily ? 0 : int.tryParse(dayCtrl.text) ?? -1;
                  if (!_dayValid(freq, newDay)) {
                    showAppToast(ctx, '请输入有效的日期');
                    return;
                  }
                  day = newDay;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    dayCtrl.dispose();
    if (result != true) return;
    if (!mounted) return;
    try {
      await _service.setRecurrence(
        r.source.id,
        Recurrence(
          freq: freq,
          day: day,
          enabled: r.rule.enabled,
          auto: auto,
          sid: r.rule.sid,
        ),
      );
      await _refresh();
      if (mounted) { showAppToast(context, '周期已更新'); }
    } on StateError catch (e) {
      if (mounted) { showAppToast(context, e.message); }
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  int _defaultDay(String freq) => switch (freq) {
        'weekly' => 1,
        'monthly' => 1,
        'yearly' => 101,
        _ => 0,
      };

  String _dayHint(String freq) => switch (freq) {
        'weekly' => '星期几（1-7，周一=1）',
        'monthly' => '每月第几天（1-31）',
        'yearly' => '月日（如 815）',
        _ => '',
      };

  bool _dayValid(String freq, int day) => switch (freq) {
        'daily' => true,
        'weekly' => day >= 1 && day <= 7,
        'monthly' => day >= 1 && day <= 31,
        'yearly' => day >= 101 && day <= 1231,
        _ => false,
      };
}
