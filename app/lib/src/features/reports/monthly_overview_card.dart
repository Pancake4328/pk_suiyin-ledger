import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/money_aggregator.dart';
import '../../shared/report_cache.dart';
import '../../shared/ui/metric_grid.dart';
import '../../shared/ui/section_card.dart';

/// 支出「红」与收入「绿」（低饱和，配合浅色系主题）
const Color _expenseColor = Color(0xFFC0654F);
const Color _incomeColor = Color(0xFF3E9C6D);

/// 月度收支总览数据（纯数据类，可测试）。
class MonthlyOverviewData {
  const MonthlyOverviewData({
    required this.expense,
    required this.income,
    required this.balance,
    this.momPercent,
  });

  /// 当月支出（分）。
  final int expense;

  /// 当月收入（分）。
  final int income;

  /// 当月结余（分）= income - expense。
  final int balance;

  /// 环比上月支出变化百分比（正为增、负为减）；上月无支出时为 null。
  final int? momPercent;

  bool get hasMom => momPercent != null;

  /// 计算某账本某区间收支总览（含环比前一等长区间）。
  static Future<MonthlyOverviewData> compute(
    AppDatabase db, {
    required int journalId,
    required DateTime month,
    DateTime? start,
    DateTime? end,
  }) async {
    final curStart = start ?? DateTime(month.year, month.month, 1);
    final curEnd = end ??
        DateTime(month.year, month.month + 1, 1)
            .subtract(const Duration(microseconds: 1));
    final len = curEnd.difference(curStart).inDays + 1;
    final prevEnd = curStart.subtract(const Duration(microseconds: 1));
    final prevStart = curStart.subtract(Duration(days: len));
    final current = _sum(db, journalId, curStart, curEnd);
    final previous = _sum(db, journalId, prevStart, prevEnd);
    final cur = await current;
    final prev = await previous;
    final expense = cur['expense']!;
    final income = cur['income']!;
    final prevExpense = prev['expense']!;
    int? momPercent;
    if (prevExpense > 0) {
      momPercent = (((expense - prevExpense) * 100) / prevExpense).round();
    }
    return MonthlyOverviewData(
      expense: expense,
      income: income,
      balance: income - expense,
      momPercent: momPercent,
    );
  }

  static Future<Map<String, int>> _sum(
    AppDatabase db,
    int journalId,
    DateTime start,
    DateTime end,
  ) {
    return MoneyAggregator.sumByType(
      db,
      journalId: journalId,
      start: start,
      end: end,
    );
  }
}

/// 月度收支总览卡片：结余 / 支出 / 收入 / 环比（2×2 指标网格）。
///
/// UI v3：数据口径与缓存键完全不变，仅重做展示形态。
class MonthlyOverviewCard extends ConsumerWidget {
  const MonthlyOverviewCard({
    super.key,
    required this.journalId,
    required this.month,
    this.start,
    this.end,
    this.title = '月度收支总览',
  });

  final int? journalId;
  final DateTime month;

  /// 可选区间（洞察周/年/自定义粒度时传入）；为空时按 [month] 推导当月。
  final DateTime? start;
  final DateTime? end;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journalId = this.journalId;
    if (journalId == null) {
      return const SectionCard(child: Text('请先选择账本'));
    }
    final db = ref.watch(databaseProvider);
    return FutureBuilder<MonthlyOverviewData>(
      future: cachedReportAggregate(
        'monthly-$journalId-${start?.microsecondsSinceEpoch ?? DateTime(month.year, month.month).microsecondsSinceEpoch}-${end?.microsecondsSinceEpoch ?? DateTime(month.year, month.month + 1).subtract(const Duration(microseconds: 1)).microsecondsSinceEpoch}',
        () => MonthlyOverviewData.compute(
          db,
          journalId: journalId,
          month: month,
          start: start,
          end: end,
        ),
      ),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SectionCard(
            title: title,
            child: Text('加载失败：${snapshot.error}'),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return SectionCard(
            title: title,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ),
          );
        }
        return SectionCard(
          title: title,
          child: MetricGrid(
            centered: true,
            compact: true,
            dense: true,
            items: [
              MetricItem(
                label: '结余',
                value: formatFen(data.balance),
                valueColor: Theme.of(context).colorScheme.primary,
                dotColor: Theme.of(context).colorScheme.primary,
              ),
              MetricItem(
                label: '环比',
                value: _momText(data),
                valueColor: _momColor(context, data),
                sub: data.hasMom ? '较上一周期支出' : null,
              ),
              MetricItem(
                label: '支出',
                value: formatFen(data.expense),
                valueColor: _expenseColor,
                dotColor: _expenseColor,
              ),
              MetricItem(
                label: '收入',
                value: formatFen(data.income),
                valueColor: _incomeColor,
                dotColor: _incomeColor,
              ),
            ],
          ),
        );
      },
    );
  }

  String _momText(MonthlyOverviewData data) {
    final mom = data.momPercent;
    if (mom == null) return '—';
    return mom >= 0 ? '↑$mom%' : '↓${-mom}%';
  }

  Color _momColor(BuildContext context, MonthlyOverviewData data) {
    final mom = data.momPercent;
    if (mom == null) {
      return Theme.of(context).textTheme.bodySmall?.color ??
          const Color(0xFF98A0AE);
    }
    return mom >= 0 ? _expenseColor : _incomeColor;
  }
}
