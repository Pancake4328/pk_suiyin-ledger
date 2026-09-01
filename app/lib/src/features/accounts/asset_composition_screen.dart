import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import 'accounts_providers.dart';

/// 资产构成页（T2）：六类账户活跃余额占比环形图。
class AssetCompositionScreen extends ConsumerWidget {
  const AssetCompositionScreen({super.key});

  static const _typeOrder = [
    ('cash', '现金', Color(0xFF4CAF50)),
    ('savings', '银行卡', Color(0xFF2196F3)),
    ('credit', '信用卡', Color(0xFFF44336)),
    ('wechat', '微信', Color(0xFF9CCC65)),
    ('alipay', '支付宝', Color(0xFF00BCD4)),
    ('other', '其他', Color(0xFF9E9E9E)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsControllerProvider);
    final sums = <String, double>{};
    for (final a in accounts) {
      if (!a.active) continue;
      sums[a.type] = (sums[a.type] ?? 0) + a.balance / 100;
    }
    final sections = <PieChartSectionData>[];
    final labels = <String>[];
    for (final (type, name, color) in _typeOrder) {
      final v = sums[type] ?? 0;
      if (v != 0) {
        sections.add(PieChartSectionData(
          value: v.abs(),
          title: name,
          color: color,
          radius: 56,
          titleStyle: const TextStyle(fontSize: 11),
        ));
        labels.add('$name ${formatFen((v * 100).round())}');
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('资产构成')),
      body: sections.isEmpty
          ? const Center(child: Text('暂无数据'))
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Expanded(
                    child: PieChart(
                      PieChartData(
                        sections: sections,
                        centerSpaceRadius: 48,
                        sectionsSpace: 2,
                      ),
                    ),
                  ),
                  for (final l in labels)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(l,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}