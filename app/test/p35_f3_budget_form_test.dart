import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_edit_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十五期 F3：新增/编辑预算表单（循环粒度 + 起始规则 + 上下文锚点 + 一次性区间）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late BudgetsController budgets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('f3', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    budgets = container.read(budgetsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpForm(WidgetTester tester, {DateTime? reference, BudgetBrief? budget}) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: BudgetEditScreen(referenceDate: reference, budget: budget),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enterAmount(WidgetTester tester, String v) async {
    await tester.enterText(find.byType(TextFormField).first, v);
    await tester.pumpAndSettle();
  }

  testWidgets('默认（8 月上下文）：循环粒度可选 日/周/月/季/年', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    expect(find.text('循环预算'), findsOneWidget);
    for (final label in ['日', '周', '月', '季', '年']) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget,
          reason: '缺少循环粒度 $label');
    }
  });

  testWidgets('每月 5 号：锚点落在所选 8 月（不是今天所在月）', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    await enterAmount(tester, '100');
    // 选"月"粒度并设第 5 天
    await tester.tap(find.widgetWithText(ChoiceChip, '月'));
    await tester.pumpAndSettle();
    // 三十六期 F2：起始日改为底部弹层选择器
    await tester.tap(find.text('每月第几天'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 号').last);
    await tester.pumpAndSettle();
    // 预览应显示 8/5 起
    expect(find.textContaining('本期 2026-08-05'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await budgets.load();
    final b = budgets.state.single;
    expect(b.periodStart, DateTime(2026, 8, 5), reason: '锚点必须落在所选 8 月');
    expect(b.period, BudgetPeriod.month);
    final w = BudgetsController.windowOf(b, reference: DateTime(2026, 8, 20));
    expect(w.start, DateTime(2026, 8, 5));
    expect(w.end, DateTime(2026, 9, 5));
  });

  testWidgets('每周三：锚点 = 所选月内最后一个周三（8 月 → 8/26）', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    await enterAmount(tester, '50');
    await tester.tap(find.widgetWithText(ChoiceChip, '周'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '周三'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await budgets.load();
    final b = budgets.state.single;
    expect(b.period, BudgetPeriod.week);
    expect(b.periodStart.weekday, DateTime.wednesday);
    expect(b.periodStart, DateTime(2026, 8, 26));
    final w = BudgetsController.windowOf(b, reference: DateTime(2026, 9, 10));
    expect(w.start, DateTime(2026, 9, 9), reason: '逐周推进');
    expect(w.end.difference(w.start).inDays, 7);
  });

  testWidgets('一次性预算：自定义起止（结束含当天），锚点=开始日期', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    await enterAmount(tester, '80');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('开始日期'), findsOneWidget);
    expect(find.text('结束日期'), findsOneWidget);

    // 开始日期：默认取上下文（8/1），直接确定
    await tester.tap(find.text('开始日期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('2026-08-01'), findsOneWidget, reason: '开始日期已选中');

    // 结束日期：同样先取默认（8/1），保证单日区间合法
    await tester.tap(find.text('结束日期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await budgets.load();
    final b = budgets.state.single;
    expect(b.recurring, isFalse);
    expect(b.periodStart, DateTime(2026, 8, 1), reason: '锚点 = 开始日期');
    expect(b.endDate, DateTime(2026, 8, 1));
    final w = BudgetsController.windowOf(b, reference: DateTime(2026, 8, 1));
    expect(w.end, DateTime(2026, 8, 2), reason: '结束含当天 → 终点为次日零点');
  });

  testWidgets('编辑已有预算：锚点与规则保持（改金额不挪锚点）', (tester) async {
    await budgets.create(
      journalId: journalId,
      period: BudgetPeriod.month,
      amount: 50000,
      periodStart: DateTime(2026, 3, 5),
    );
    await budgets.load();
    final b = budgets.state.single;

    await pumpForm(tester, budget: b);
    await enterAmount(tester, '888');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await budgets.load();
    final after = budgets.state.single;
    expect(after.amount, 88800);
    expect(after.periodStart, DateTime(2026, 3, 5), reason: '改金额不得移动锚点');
  });
}
