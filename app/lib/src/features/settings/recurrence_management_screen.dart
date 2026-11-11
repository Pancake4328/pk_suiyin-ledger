import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/data_revision.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/amount_text.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/tag_pill.dart';
import '../accounts/accounts_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/recurrence.dart';
import '../transactions/recurrence_editor.dart';
import '../transactions/recurrence_service.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/tx_detail_screen.dart';
import 'recurrence_generated_screen.dart';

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

  /// 三十八期 F4：最近一次启动自动补齐失败原因（null = 正常）。
  String? _lastError;
  List<RecurrenceRuleView> _rules = const [];
  Map<int, Category> _categories = {};

  RecurrenceService get _service =>
      RecurrenceService(ref.read(databaseProvider));

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 进入页面只做**聚合统计**：规则/条数/合计由 SQL 聚合查询取得，
  /// 不加载生成明细；明细在二级页（[RecurrenceGeneratedScreen]）按需分页加载。
  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    final service = RecurrenceService(db);
    final rules = await service.listRules(journalId: journalId);
    final cats = await db.select(db.categories).get();
    final lastError = await RecurrenceService.readLastError();
    if (!mounted) return;
    setState(() {
      _rules = rules;
      _categories = {for (final c in cats) c.id: c};
      _loading = false;
      _lastError = lastError;
    });
  }

  /// 变更后刷新：重载全局流水/余额（生成记录会改变余额与账单）并重载本页统计。
  /// 仅由增删改/生成等**变更操作**调用；进入页面与下拉刷新只走 [_load] 聚合统计。
  Future<void> _refresh() async {
    await ref.read(transactionsControllerProvider.notifier).loadInitial();
    await ref.read(accountsControllerProvider.notifier).load();
    // 四十期 F2：批量生成直接写库 → 广播，让账单页/统计/账户详情等自动刷新
    ref.read(dataRevisionProvider.notifier).bump();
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

  /// 三十八期 F5：「补齐全部历史」——把该规则从创建至今所有到期期次一次生成。
  ///
  /// - 期间显示**进度**（已生成 N 期）并可**取消**（已生成的保留，幂等可续）；
  /// - 单次上限 5000 期（超出提示分批，再点一次继续）；
  /// - 复用 [_generateOne] 的同一实现（口径一致），完成后刷新页面。
  Future<void> _backfillAll(RecurrenceRuleView r) async {
    final id = r.source.id;
    if (_generatingRules.contains(id)) return;
    var cancelled = false;
    var generated = 0;
    final progress = ValueNotifier<int>(0);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('正在补齐全部历史'),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              LinearProgressIndicator(value: null),
              const SizedBox(height: 10),
              Text('已生成 $value 期…（最多 5000 期/次）',
                  style: const TextStyle(fontSize: AppTokens.fontGroupTitle)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.of(ctx).pop();
            },
            child: const Text('取消'),
          ),
        ],
      ),
    ).ignore();

    if (!mounted) return;
    setState(() => _generatingRules.add(id));
    try {
      final outcome = await _service.generateForRule(
        id,
        maxCount: 5000,
        shouldCancel: () => cancelled,
        onProgress: (n) => progress.value = n,
      );
      generated = outcome.generated;
      if (generated > 0) {
        await _refresh();
      }
      if (!mounted) return;
      if (cancelled) {
        showAppToast(context, '已取消，已生成 $generated 期（可再次点击继续）');
      } else if (generated >= 5000) {
        showAppToast(context, '已达单次上限 5000 期，请再点一次继续');
      } else {
        showAppToast(context, generated > 0 ? '已补齐 $generated 期' : '已是最新，无需补齐');
      }
    } on StateError catch (e) {
      if (mounted) {
        showAppToast(context, e.message);
      }
    } finally {
      progress.dispose();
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
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.gapPage,
            4,
            AppTokens.gapPage,
            24,
          ),
          children: [
            // 三十八期 F4：启动自动补齐失败时给出可见提示（不再静默）
            if (_lastError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SectionCard(
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          size: 20, color: Color(0xFFC0654F)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '上次自动补齐失败：$_lastError',
                          style: const TextStyle(fontSize: AppTokens.fontGroupSubtitle),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await RecurrenceService.recordLastError(null);
                          if (mounted) setState(() => _lastError = null);
                        },
                        child: const Text('知道了'),
                      ),
                    ],
                  ),
                ),
              ),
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
              // 三十八期 F5：一次补齐该规则的全部历史到期期次（带进度/取消/上限）
              IconButton(
                tooltip: '补齐全部历史',
                icon: const Icon(Icons.history, size: 20),
                onPressed: (r.rule.enabled && !generating)
                    ? () => _backfillAll(r)
                    : null,
              ),
              const SizedBox(width: 4),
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
                  onPressed: () => _openGenerated(r),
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

  /// 卡片按钮 → 二级页（只加载该规则的生成记录，按需分页）。
  /// 返回后刷新本页聚合统计（二级页可能删除了记录）。
  Future<void> _openGenerated(RecurrenceRuleView r) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecurrenceGeneratedScreen(view: r),
      ),
    );
    await _load();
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
    final draft = await showRecurrenceEditor(
      context,
      title: '修改周期',
      freq: r.rule.freq,
      day: r.rule.day,
      auto: r.rule.auto,
    );
    if (draft == null) return;
    if (!mounted) return;
    try {
      await _service.setRecurrence(
        r.source.id,
        Recurrence(
          freq: draft.freq,
          day: draft.day,
          enabled: r.rule.enabled,
          auto: draft.auto,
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

}
