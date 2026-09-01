import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import '../home/home_screen.dart' show AddAccountDialog;
import '../transactions/quick_entry_screen.dart';
import 'account_detail_screen.dart';
import 'accounts_providers.dart';
import 'asset_composition_screen.dart';
import 'net_worth_trend_screen.dart';

/// 资产页（T2 重构）：净资产大卡 → 总资产/总负债 → 净值趋势/资产构成按钮 → 按类型分组账户卡片。
class AssetsScreen extends ConsumerStatefulWidget {
  const AssetsScreen({super.key});

  @override
  ConsumerState<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends ConsumerState<AssetsScreen> {
  static const _typeOrder = [
    ('cash', '现金'),
    ('savings', '银行卡'),
    ('credit', '信用卡'),
    ('wechat', '微信'),
    ('alipay', '支付宝'),
    ('other', '其他'),
  ];

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsControllerProvider);
    final active = accounts.where((a) => a.active).toList();
    var assets = 0;
    var debts = 0;
    for (final a in active) {
      if (a.type == 'credit') {
        debts += a.balance.abs();
      } else {
        assets += a.balance;
      }
    }
    final net = assets - debts;

    return Scaffold(
      appBar: AppBar(title: const Text('资产')),
      body: accounts.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('还没有账户'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AddAccountDialog(),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('新建账户'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                // 净资产大卡
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('净资产', style: TextStyle(fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        formatFen(net),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          color: net < 0 ? Colors.red : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => QuickEntryScreen(
                                  initialType: 'adjust'),
                            ),
                          ),
                          child: const Text('调账'),
),
                      ),
                  ],
                  ),
                ),
                const SizedBox(height: 12),
                // 总资产 / 总负债 左右
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('总资产', style: TextStyle(fontSize: 12)),
                            const SizedBox(height: 4),
                            Text(
                              formatFen(assets),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: Colors.teal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('总负债', style: TextStyle(fontSize: 12)),
                            const SizedBox(height: 4),
                            Text(
                              formatFen(debts),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 净值趋势 / 资产构成 按钮
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const NetWorthTrendScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.trending_up),
                        label: const Text('净值趋势'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AssetCompositionScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.pie_chart_outline),
                        label: const Text('资产构成'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 按类型分组账户卡片
                for (final (type, typeName) in _typeOrder)
                  if (accounts.any((a) => a.type == type)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                      child: Text(
                        typeName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final a in accounts.where((a) => a.type == type))
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Text(a.icon,
                              style: const TextStyle(fontSize: 22)),
                          title: Text(
                            a.name + (a.active ? '' : '（停用）'),
                            style: a.active
                                ? null
                                : const TextStyle(color: Colors.grey),
                          ),
                          trailing: Text(
                            (a.balance < 0 ? '-' : '') +
                                formatFen(a.balance.abs()),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: a.balance < 0
                                  ? Colors.red
                                  : Colors.teal,
                            ),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AccountDetailScreen(
                                  accountId: a.id),
                            ),
                          ),
                        ),
                      ),
                  ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AddAccountDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('新建账户'),
                ),
              ],
            ),
    );
  }
}