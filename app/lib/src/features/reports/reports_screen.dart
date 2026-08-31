import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database_provider.dart';
import '../../shared/report_cache.dart';
import '../../shared/time_range_selector.dart';
import '../import_export/alipay_import_panel.dart';
import '../import_export/excel_import_panel.dart';
import '../import_export/export_saver.dart';
import '../import_export/export_service.dart';
import '../import_export/import_panel.dart';
import '../import_export/wechat_import_panel.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_providers.dart';
import 'accounts_overview.dart';
import 'budget_vs_actual_chart.dart';
import 'category_pie_chart.dart';
import 'monthly_overview_card.dart';
import 'trend_chart.dart';
import 'year_compare_chart.dart';

/// 简易报表页：当前只展示月度收支总览卡片，后续 M2.2-M2.6 逐步加卡片。
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _journalsLoaded = false;
  DateTime _month = DateTime.now();

  void _ensureJournalsLoaded() {
    if (_journalsLoaded) return;
    _journalsLoaded = true;
    Future(() async {
      await ref.read(journalsControllerProvider.notifier).load();
    });
  }

  void _onImport(String kind) {
    final builder = switch (kind) {
      'alipay' => const AlipayImportPanel(),
      'wechat' => const WechatImportPanel(),
      'excel' => const ExcelImportPanel(),
      _ => const ImportPanel(),
    };
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => builder),
    );
  }

  Future<void> _onExport(String format) async {
    final messenger = ScaffoldMessenger.of(context);
    final journalId =
        ref.read(journalsControllerProvider.notifier).currentJournalId;
    if (journalId == null) {
      messenger
          .showSnackBar(const SnackBar(content: Text('未选择账本，无法导出')));
      return;
    }
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final filename = '流水导出_$stamp.$format';
    String content;
    try {
      final service = ExportService(ref.read(databaseProvider));
      content = format == 'json'
          ? await service.exportJson(journalId: journalId)
          : await service.exportCsv(journalId: journalId);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
      return;
    }
    if (!mounted) return;
    final path = await saveToFile(context, filename, content);
    if (!mounted) return;
    final message = kIsWeb
        ? '已开始下载'
        : (path != null ? '已导出到：$path' : '已取消导出');
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    _ensureJournalsLoaded();
    ref.listen(transactionsControllerProvider, (prev, next) {
      reportCache.clear();
    });
    final journalController = ref.read(journalsControllerProvider.notifier);
    final journals = ref.watch(journalsControllerProvider);
    final journalId = journalController.currentJournalId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('报表'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.file_upload),
            tooltip: '导入',
            onSelected: _onImport,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'csv', child: Text('导入 CSV')),
              PopupMenuItem(value: 'excel', child: Text('导入 Excel')),
              PopupMenuItem(value: 'alipay', child: Text('导入支付宝账单')),
              PopupMenuItem(value: 'wechat', child: Text('导入微信账单')),
            ],
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.file_download),
            tooltip: '导出',
            onSelected: _onExport,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'csv', child: Text('导出 CSV')),
              PopupMenuItem(value: 'json', child: Text('导出 JSON')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (journals.length > 1)
            DropdownButtonFormField<int>(
              initialValue: journalId,
              decoration: const InputDecoration(labelText: '账本'),
              items: [
                for (final journal in journals)
                  DropdownMenuItem(
                    value: journal.id,
                    child: Text(journal.name),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  journalController.setCurrentJournal(value);
                }
              },
            )
          else if (journals.isNotEmpty && journalId != null)
            Text(
              '账本：${journals.firstWhere((j) => j.id == journalId).name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          const SizedBox(height: 8),
          TimeRangeSelector(
            initialMonth: DateTime(_month.year, _month.month),
            onMonthChanged: (month) => setState(() => _month = month),
          ),
          const SizedBox(height: 8),
          MonthlyOverviewCard(journalId: journalId, month: _month),
          const SizedBox(height: 8),
          CategoryPieChart(journalId: journalId, month: _month),
          const SizedBox(height: 8),
          TrendChart(
            journalId: journalId,
            start: DateTime(_month.year, _month.month, 1),
            end: DateTime(
              _month.year,
              _month.month + 1,
              1,
            ).subtract(const Duration(microseconds: 1)),
          ),
          const SizedBox(height: 8),
          TrendChart(
            journalId: journalId,
            start: DateTime(_month.year, _month.month, 1),
            end: DateTime(
              _month.year,
              _month.month + 1,
              1,
            ).subtract(const Duration(microseconds: 1)),
          ),
          const SizedBox(height: 8),
          AccountsOverview(journalId: journalId),
          const SizedBox(height: 8),
          YearCompareChart(journalId: journalId),
          const SizedBox(height: 8),
          BudgetVsActualChart(journalId: journalId),
        ],
      ),
    );
  }
}