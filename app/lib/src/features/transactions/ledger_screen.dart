import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_management_screen.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_controller.dart';
import '../transactions/transactions_providers.dart';
import 'search_screen.dart';

const _ledgerTypeIcons = {
  'expense': '⬇️',
  'income': '⬆️',
  'transfer': '🔄',
  'adjust': '🔄',
};

Color _ledgerTypeColor(String type) => switch (type) {
      'expense' => Colors.red,
      'income' => Colors.green,
      _ => Colors.orange,
    };

String _ledgerAmountText(String type, int amount) {
  if (type == 'adjust' || type == 'transfer') {
    final sign = amount >= 0 ? '+' : '-';
    return sign + formatFen(amount.abs());
  }
  final sign = type == 'expense' ? '-' : '+';
  return sign + formatFen(amount);
}

/// 账单页：账本名(→账本管理)+搜索(→搜索页)+年月选择+收支结余+按月分组流水。
class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key});

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2020, 1),
      lastDate: DateTime(now.year, now.month),
      helpText: '选择月份',
      initialDatePickerMode: DatePickerMode.year,
    );
    if (picked != null && mounted) {
      setState(() => _month = DateTime(picked.year, picked.month));
    }
  }

  /// 详情弹窗（R2b 将替换为完整版）；当前占位避免编译错误。
  void _showDetail(BuildContext context, TransactionBrief t) {}

  @override
  Widget build(BuildContext context) {
    final journals = ref.watch(journalsControllerProvider);
    final journalCtrl = ref.read(journalsControllerProvider.notifier);
    final transactions = ref.watch(transactionsControllerProvider);
    final categoryNodes = ref.watch(categoriesControllerProvider);

    final journalName = journals.isEmpty
        ? '记账'
        : (journals.firstWhere(
            (j) => j.id == journalCtrl.currentJournalId,
            orElse: () => journals.first,
          )).name;

    final allCategories = <int, String>{
      for (final node in _flattenAll(categoryNodes))
        node.category.id: node.category.name,
    };

    final monthTx = transactions
        .where((t) =>
            t.datetime.year == _month.year && t.datetime.month == _month.month)
        .toList();

    var income = 0;
    var expense = 0;
    for (final t in monthTx) {
      if (t.type == 'income' || t.type == 'transfer_in') {
        income += t.amount;
      } else if (t.type == 'expense' || t.type == 'transfer_out') {
        expense += t.amount;
      }
    }
    final balance = income - expense;

    final byDay = <String, List<TransactionBrief>>{};
    for (final t in monthTx) {
      final key = DateFormat('yyyy-MM-dd').format(t.datetime);
      byDay.putIfAbsent(key, () => []).add(t);
    }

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
              const Icon(Icons.book_outlined, size: 18),
              const SizedBox(width: 6),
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
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _month.isAfter(DateTime(2020, 1))
                      ? () => setState(
                          () => _month = DateTime(_month.year, _month.month - 1))
                      : null,
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickMonth,
                    child: Center(
                      child: Text(
                        '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _month.isBefore(
                          DateTime(DateTime.now().year, DateTime.now().month))
                      ? () => setState(
                          () => _month = DateTime(_month.year, _month.month + 1))
                      : null,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _stat('收入', income, Colors.green),
                _stat('支出', expense, Colors.red),
                _stat('结余', balance,
                    balance >= 0 ? Colors.teal : Colors.orange),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: monthTx.isEmpty
                ? const Center(child: Text('本月暂无流水'))
                : ListView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      for (final day in byDay.keys) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                          child: Row(
                            children: [
                              Text(
                                day,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const Spacer(),
                              Text(
                                _dayTotal(byDay[day]!),
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        for (final t in byDay[day]!)
                          ListTile(
                            dense: true,
                            leading: Text(
                              _ledgerTypeIcons[t.type] ?? '•',
                              style: const TextStyle(fontSize: 18),
                            ),
                            title: Text(allCategories[t.categoryId] ?? '—'),
                            subtitle: Text(
                                DateFormat('HH:mm').format(t.datetime)),
                            trailing: Text(
                              _ledgerAmountText(t.type, t.amount),
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: _ledgerTypeColor(t.type),
                              ),
                            ),
                            onTap: () => _showDetail(context, t),
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, int fen, Color color) {
    return Column(
      children: [
        Text(label,
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(
          (label == '结余' ? '' : (label == '支出' ? '-' : '+')) + formatFen(fen),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  String _dayTotal(List<TransactionBrief> list) {
    var income = 0;
    var expense = 0;
    for (final t in list) {
      if (t.type == 'income' || t.type == 'transfer_in') {
        income += t.amount;
      } else if (t.type == 'expense' || t.type == 'transfer_out') {
        expense += t.amount;
      }
    }
    final v = income - expense;
    final sign = v >= 0 ? '+' : '-';
    return '$sign${formatFen(v.abs())}';
  }

  static List<dynamic> _flattenAll(List<dynamic> nodes) {
    final result = <dynamic>[];
    for (final node in nodes) {
      result.add(node);
      result.addAll(_flattenAll(node.children ?? const []));
    }
    return result;
  }
}