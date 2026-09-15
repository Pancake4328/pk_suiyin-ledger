import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/asset_composition_screen.dart';
import 'package:suiyin_ledger/src/features/reports/category_pie_chart.dart';
import 'package:suiyin_ledger/src/shared/labeled_pie_chart.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';

/// 用固定账户列表替换控制器（本测试只验证资产构成页的图表布局与图例口径）。
class _FakeAccountsController extends AccountsController {
  _FakeAccountsController(this._rows);

  final List<AccountBrief> _rows;

  @override
  List<AccountBrief> build() => _rows;
}

AccountBrief _brief({
  required int id,
  required String name,
  required String type,
  required int balance,
  bool active = true,
}) =>
    AccountBrief(
      id: id,
      journalId: 1,
      name: name,
      type: type,
      initialBalance: balance,
      balance: balance,
      icon: '💳',
      color: null,
      active: active,
      note: null,
    );

Widget _app(List<AccountBrief> rows) => ProviderScope(
      overrides: [
        accountsControllerProvider
            .overrideWith(() => _FakeAccountsController(rows)),
      ],
      child: const MaterialApp(home: AssetCompositionScreen()),
    );

void main() {
  testWidgets('资产构成页：环形图自适应高度且水平居中，图例与金额口径不变', (tester) async {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final rows = <AccountBrief>[
      _brief(id: 1, name: '钱包', type: 'cash', balance: 100000),
      _brief(id: 2, name: '工资卡', type: 'savings', balance: 50000),
      _brief(id: 3, name: '招行信用卡', type: 'credit', balance: -30000),
      _brief(id: 4, name: '微信零钱', type: 'wechat', balance: 20000),
      _brief(id: 5, name: '支付宝余额', type: 'alipay', balance: 10000),
      _brief(id: 6, name: '其他账户', type: 'other', balance: 5000),
      // 停用账户不参与构成
      _brief(id: 7, name: '停用现金', type: 'cash', balance: 9999, active: false),
    ];

    await tester.pumpWidget(_app(rows));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(SectionCard), findsOneWidget);
    expect(find.byType(LabeledPieChart), findsOneWidget);

    // 图例：六类名 + 按类型汇总金额（信用卡取绝对值）
    for (final name in ['现金', '银行卡', '信用卡', '微信', '支付宝', '其他']) {
      expect(find.text(name), findsOneWidget, reason: '缺少图例：$name');
    }
    expect(find.text('¥1,000.00'), findsOneWidget); // 现金
    expect(find.text('¥500.00'), findsOneWidget); // 银行卡
    expect(find.text('¥-300.00'), findsOneWidget); // 信用卡（负债为负）
    expect(find.text('¥200.00'), findsOneWidget); // 微信
    expect(find.text('¥100.00'), findsOneWidget); // 支付宝
    expect(find.text('¥50.00'), findsOneWidget); // 其他

    // 图高由组件按标签分布自适应，不再是固定 220
    final card = tester.getRect(find.byType(SectionCard));
    final chart = tester.getRect(find.byType(LabeledPieChart));
    expect(chart.height, greaterThan(0));
    expect(chart.height, lessThan(220));
    // 在卡片容器内水平居中（与分类占比图同一布局约束）
    expect(chart.center.dx, closeTo(card.center.dx, 0.5));
    expect(chart.left, greaterThanOrEqualTo(card.left));
    expect(chart.right, lessThanOrEqualTo(card.right));
    // 图与图例之间无挤压/重叠
    final firstLegend = tester.getRect(find.text('现金'));
    expect(firstLegend.top, greaterThanOrEqualTo(chart.bottom));
  });

  testWidgets('资产构成页：无活跃账户时显示空态，不渲染图表', (tester) async {
    await tester.pumpWidget(_app(const []));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('暂无数据'), findsOneWidget);
    expect(find.byType(LabeledPieChart), findsNothing);
  });

  testWidgets('分类占比图：同款 LabeledPieChart 布局回归', (tester) async {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    const data = <CategoryPieRow>[
      (categoryId: 1, amount: 9000, name: '餐饮'),
      (categoryId: 2, amount: 4000, name: '交通'),
      (categoryId: 3, amount: 500, name: '住房'),
      (categoryId: 4, amount: 300, name: '购物'),
      (categoryId: 5, amount: 200, name: '娱乐'),
      (categoryId: 6, amount: 100, name: '医疗'),
    ];
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CategoryPieCardView(type: 'expense', total: 14100, data: data),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(LabeledPieChart), findsOneWidget);
    expect(find.text('占比总和 = 总支出'), findsOneWidget);
    expect(find.text('¥141.00'), findsOneWidget);
  });
}
