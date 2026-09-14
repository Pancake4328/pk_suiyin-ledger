import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import '../../shared/labeled_pie_chart.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import 'accounts_providers.dart';

/// 资产构成页（T2）：六类账户活跃余额占比饼图 + 图例。
/// 十期 Q3：饼图改用统一自绘组件（折线引导线 + 全量标注）；容器高度随类型数自适应，不再固定。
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
    final data = <({String name, double value, Color color})>[
      for (final (type, name, color) in _typeOrder)
        if ((sums[type] ?? 0) != 0)
          (name: name, value: (sums[type] ?? 0).abs(), color: color),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('资产构成')),
      body: data.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.donut_small_outlined,
                title: '暂无数据',
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 图高固定；整体高度随图例行数（账户类型数）自适应
                    LabeledPieChart(data: data, height: 220),
                    const SizedBox(height: 8),
                    for (final (type, name, color) in _typeOrder)
                      if ((sums[type] ?? 0) != 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                    color: color, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 8),
                              Text(name,
                                  style: Theme.of(context).textTheme.bodyMedium),
                              const Spacer(),
                              Text(
                                formatFen(((sums[type] ?? 0) * 100).round()),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ),
    );
  }
}
