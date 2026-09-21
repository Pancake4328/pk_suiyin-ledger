import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/amount_format.dart';
import '../../shared/app_theme.dart';
import '../../shared/labeled_pie_chart.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import 'accounts_providers.dart';

/// 资产构成页（T2）：六类账户活跃余额占比环形图 + 图例。
/// 十期 Q3：饼图改用统一自绘组件（折线引导线 + 全量标注）。
/// 十八期 F2：与「分类占比图」采用**完全一致的布局与尺寸约束**——不传入固定图高，
/// 由 [LabeledPieChart] 按标签分布自适应计算高度，环形图在卡片容器内水平/垂直居中，
/// 图与图例之间保留正常间距、无挤压。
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
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.gapPage,
                vertical: 16,
              ),
              child: SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 图高由 [LabeledPieChart] 按标签分布自适应（与分类占比图一致）
                    LabeledPieChart(data: data),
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
