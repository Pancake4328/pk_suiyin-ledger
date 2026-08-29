import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../shared/amount_format.dart';
import '../accounts/accounts_providers.dart';
import '../auth/auth_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_providers.dart';

/// 主页数据加载只触发一次，避免空态反复 reload 造成重建循环。
final _homeDataLoadedProvider = StateProvider<bool>((ref) => false);

const _typeChinese = {
  'expense': '支出',
  'income': '收入',
  'adjust': '调整',
};

const _typeIcons = {
  'expense': '⬇️',
  'income': '⬆️',
  'adjust': '🔄',
};

Color _typeColor(String type) => switch (type) {
      'expense' => Colors.red,
      'income' => Colors.green,
      _ => Colors.orange,
    };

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
    });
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

    final journalName = journals.isEmpty ? '记账' : journals.first.name;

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

    return Scaffold(
      appBar: AppBar(
        title: Text(journalName),
        actions: [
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
          Text('账户', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          if (accounts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('还没有账户，点右下角+新建')),
            )
          else
            ...accounts.map(
              (a) => ListTile(
                leading: Text(a.icon, style: const TextStyle(fontSize: 24)),
                title: Text(a.name),
                trailing: Text(
                  formatFen(a.balance),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          const Divider(),
          Text('近期流水', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('暂无流水')),
            )
          else
            ...recent.map(
              (t) => ListTile(
                leading: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 40),
                  child: Text(
                    _typeIcons[t.type] ?? '•',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
                title: Text(categoryName(t.categoryId, t.type)),
                subtitle: Text(DateFormat('yyyy-MM-dd HH:mm').format(t.datetime)),
                trailing: Text(
                  _amountText(t.type, t.amount),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _typeColor(t.type),
                  ),
                ),
              ),
            ),
        ],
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