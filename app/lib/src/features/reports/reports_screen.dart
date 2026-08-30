import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/time_range_selector.dart';
import '../journals/journals_providers.dart';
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

  @override
  Widget build(BuildContext context) {
    _ensureJournalsLoaded();
    final journalController = ref.read(journalsControllerProvider.notifier);
    final journals = ref.watch(journalsControllerProvider);
    final journalId = journalController.currentJournalId;

    return Scaffold(
      appBar: AppBar(title: const Text('报表')),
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
