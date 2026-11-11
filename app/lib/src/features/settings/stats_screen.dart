import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/data_revision.dart';
import '../../shared/category_descendants.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/tx_filter_list_screen.dart';
import 'stats_service.dart';

/// 统计信息页（三十三期 F5）：全部数据来自聚合查询，不加载流水明细。
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  StatsSnapshot? _snapshot;
  bool _loading = true;
  bool _noJournal = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      if (mounted) setState(() { _loading = false; _noJournal = true; });
      return;
    }
    final snap =
        await StatsService(ref.read(databaseProvider)).load(journalId: journalId);
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 四十期 F1：数据变更（记账/编辑/周期生成/导入）后自动重载统计快照
    ref.listen(dataRevisionProvider, (prev, next) => _load());

    if (_loading) {
      return const AppScaffold(
        title: '统计信息',
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }
    final s = _snapshot;
    if (_noJournal || s == null) {
      return const AppScaffold(
        title: '统计信息',
        children: [
          SectionCard(
            child: EmptyState(
              icon: Icons.insights_outlined,
              title: '暂无数据',
              message: '当前没有可用账本',
            ),
          ),
        ],
      );
    }
    if (s.totalCount == 0) {
      return const AppScaffold(
        title: '统计信息',
        children: [
          SectionCard(
            child: EmptyState(
              icon: Icons.insights_outlined,
              title: '暂无流水',
              message: '记账后这里会按时间与分类汇总统计',
            ),
          ),
        ],
      );
    }
    return AppScaffold(
      title: '统计信息',
      children: [
        _overviewCard(s),
        _timeCard(s),
        if (s.monthly.isNotEmpty) _monthlyCard(s),
        _categoryCard(
          s,
          title: '支出分类（按一级汇总）',
          groups: s.expenseGroups,
          uncategorized: s.uncategorizedCount,
          showUncategorized: true,
          type: 'expense',
        ),
        _categoryCard(
          s,
          title: '收入分类（按一级汇总）',
          groups: s.incomeGroups,
          uncategorized: 0,
          showUncategorized: false,
          type: 'income',
        ),
        _incomeExpenseCard(s),
        if (s.accounts.isNotEmpty) _accountsCard(s),
      ],
    );
  }

  Widget _overviewCard(StatsSnapshot s) {
    return SectionCard(
      title: '总览',
      child: MetricGrid(
        columns: 2,
        showDots: false,
        items: [
          MetricItem(label: '流水总数', value: '${s.totalCount}'),
          MetricItem(label: '周期规则', value: '${s.ruleCount}'),
          MetricItem(
            label: '最早流水',
            value: s.earliest == null
                ? '—'
                : DateFormat('yyyy-MM-dd').format(s.earliest!),
          ),
          MetricItem(
            label: '最晚流水',
            value: s.latest == null
                ? '—'
                : DateFormat('yyyy-MM-dd').format(s.latest!),
          ),
        ],
      ),
    );
  }

  Widget _timeCard(StatsSnapshot s) {
    return SectionCard(
      title: '按时间区分',
      child: MetricGrid(
        columns: 2,
        showDots: false,
        items: [
          MetricItem(label: s.thisMonthLabel, value: '${s.thisMonthCount}'),
          MetricItem(label: s.lastMonthLabel, value: '${s.lastMonthCount}'),
          MetricItem(label: s.thisYearLabel, value: '${s.thisYearCount}'),
          MetricItem(label: '全部', value: '${s.totalCount}'),
        ],
      ),
    );
  }

  Widget _monthlyCard(StatsSnapshot s) {
    return SoftGroupCard(
      title: '逐月条数',
      children: [
        for (final m in s.monthly)
          SoftListTile(
            dense: true,
            title: _monthLabel(m.month),
            trailingText: '${m.count} 条',
            showChevron: true,
            onTap: () {
              final parts = m.month.split('-');
              final y = int.tryParse(parts.first) ?? 0;
              final mo = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 1;
              final start = DateTime(y, mo, 1);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TxFilterListScreen(
                    title: _monthLabel(m.month),
                    description: '该月全部流水',
                    start: start,
                    end: DateTime(y, mo + 1, 1),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _categoryCard(
    StatsSnapshot s, {
    required String title,
    required List<CategoryStatGroup> groups,
    required int uncategorized,
    required bool showUncategorized,
    required String type,
  }) {
    // 三十六期 F4：一级分类行可点开 → 该分类（含全部后代）的流水
    final nodes = ref.watch(categoriesControllerProvider);
    final parentOf = <int, int?>{};
    // 四十期 F4：现存分类 id 集合（"未分类"下钻要把"已删除分类"也算进来，与统计口径一致）
    final knownCategoryIds = <int>{};
    void walk(List<CategoryNode> list) {
      for (final n in list) {
        parentOf[n.category.id] = n.category.parentId;
        knownCategoryIds.add(n.category.id);
        walk(n.children);
      }
    }

    walk(nodes);
    final children = <Widget>[
      for (final g in groups)
        SoftListTile(
          title: g.name,
          subtitle: g.children.isEmpty
              ? null
              : g.children.map((c) => '${c.name} ${c.count} 条').join(' · '),
          leading: StoredIcon(g.icon, size: 24, fallback: AppIcons.fallbackCategory),
          trailingText: '${g.count} 条',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TxFilterListScreen(
                title: g.name,
                description: '${type == 'expense' ? '支出' : '收入'} · 含全部子分类',
                categoryIds:
                    descendantCategoryIds([g.categoryId], parentOf),
                type: type,
              ),
            ),
          ),
        ),
      if (showUncategorized && uncategorized > 0)
        SoftListTile(
          title: '未分类',
          leading: const Icon(Icons.help_outline, size: 22),
          trailingText: '$uncategorized 条',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TxFilterListScreen(
                title: '未分类流水',
                description: '无分类或分类已删除的流水（不限类型）',
                onlyUncategorized: true,
                knownCategoryIds: knownCategoryIds,
              ),
            ),
          ),
        ),
    ];
    if (children.isEmpty) {
      return SoftGroupCard(
        title: title,
        children: [
          SoftListTile(dense: true, title: '暂无数据', trailingText: '0 条'),
        ],
      );
    }
    return SoftGroupCard(title: title, children: children);
  }

  Widget _incomeExpenseCard(StatsSnapshot s) {
    return SectionCard(
      title: '收入 / 支出合计',
      child: MetricGrid(
        columns: 2,
        showDots: false,
        items: [
          MetricItem(
            label: '收入笔数',
            value: '${s.incomeCount}',
            dotColor: AppTokens.incomeColor,
          ),
          MetricItem(
            label: '收入合计',
            value: formatFen(s.incomeTotal),
            valueColor: AppTokens.incomeColor,
          ),
          MetricItem(
            label: '支出笔数',
            value: '${s.expenseCount}',
            dotColor: AppTokens.expenseColor,
          ),
          MetricItem(
            label: '支出合计',
            value: formatFen(s.expenseTotal),
            valueColor: AppTokens.expenseColor,
          ),
        ],
      ),
    );
  }

  Widget _accountsCard(StatsSnapshot s) {
    return SoftGroupCard(
      title: '各账户流水条数',
      children: [
        for (final a in s.accounts)
          SoftListTile(
            dense: true,
            title: a.name,
            trailingText: '${a.count} 条',
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TxFilterListScreen(
                  title: a.name,
                  description: '该账户全部流水',
                  accountId: a.id,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _monthLabel(String yyyyMM) {
    final parts = yyyyMM.split('-');
    if (parts.length != 2) return yyyyMM;
    final month = int.tryParse(parts[1]);
    return '${parts[0]} 年 ${month ?? parts[1]} 月';
  }
}
