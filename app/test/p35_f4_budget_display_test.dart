import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_management_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十五期 F4：预算展示适配（管理页分组/区间、主页过滤 D6=A）。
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
    await container.read(authControllerProvider.notifier).register('f4', 'pw');
    await container.read(journalsControllerProvider.notifier).load();
    journalId = container.read(journalsControllerProvider.notifier).currentJournalId!;
    budgets = container.read(budgetsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> category(String name) async => (await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: name, type: 'expense'))
      .id;

  test('主页展示范围（D6=A）：只显示 日/周/月 且进行中', () {
    final now = DateTime.now();
    BudgetBrief b(BudgetPeriod p, {bool recurring = true, DateTime? end}) =>
        BudgetBrief(
          id: 1,
          journalId: 1,
          categoryIds: const [1],
          categoryName: 'x',
          period: p,
          amount: 100,
          periodStart: BudgetsController.anchorFor(p, now),
          recurring: recurring,
          sort: 0,
          endDate: end,
        );
    for (final p in [BudgetPeriod.day, BudgetPeriod.week, BudgetPeriod.month]) {
      expect(BudgetsController.showsOnHome(b(p), now: now), isTrue,
          reason: '${p.label} 应显示在主页');
    }
    for (final p in [BudgetPeriod.quarter, BudgetPeriod.year]) {
      expect(BudgetsController.showsOnHome(b(p), now: now), isFalse,
          reason: '${p.label} 不放主页（D6=A）');
    }
    // 已结束的一次性预算不显示
    final ended = b(BudgetPeriod.month, recurring: false,
        end: DateTime(now.year, now.month, now.day - 1));
    expect(BudgetsController.showsOnHome(ended, now: now), isFalse);
  });

  testWidgets('管理页：五档周期分组标题齐全（日/周/月/季/年），并显示实际区间', (tester) async {
    final now = DateTime.now();
    final monthAnchor = DateTime(now.year, now.month, 1);
    final c1 = await category('日预算分类');
    final c2 = await category('周预算分类');
    final c3 = await category('月预算分类');
    final c4 = await category('季预算分类');
    final c5 = await category('年预算分类');
    await budgets.create(
        journalId: journalId, categoryIds: [c1], period: BudgetPeriod.day,
        amount: 1000, periodStart: DateTime(now.year, now.month, now.day));
    await budgets.create(
        journalId: journalId, categoryIds: [c2], period: BudgetPeriod.week,
        amount: 2000, periodStart: BudgetsController.anchorFor(BudgetPeriod.week, now));
    await budgets.create(
        journalId: journalId, categoryIds: [c3], period: BudgetPeriod.month,
        amount: 3000, periodStart: monthAnchor);
    await budgets.create(
        journalId: journalId, categoryIds: [c4], period: BudgetPeriod.quarter,
        amount: 4000, periodStart: BudgetsController.anchorFor(BudgetPeriod.quarter, now));
    await budgets.create(
        journalId: journalId, categoryIds: [c5], period: BudgetPeriod.year,
        amount: 5000, periodStart: DateTime(now.year, 1, 1));
    await budgets.load();

    tester.view.physicalSize = const Size(1000, 5200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: BudgetsManagementScreen()),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['分类预算 · 日', '分类预算 · 周', '分类预算 · 月', '分类预算 · 季', '分类预算 · 年']) {
      expect(find.text(label), findsOneWidget, reason: '缺少分组 $label');
    }
    // 分组顺序：日 → 周 → 月 → 季 → 年（D10=A）
    final ys = [
      for (final label in ['分类预算 · 日', '分类预算 · 周', '分类预算 · 月', '分类预算 · 季', '分类预算 · 年'])
        tester.getTopLeft(find.text(label)).dy,
    ];
    for (var i = 1; i < ys.length; i++) {
      expect(ys[i - 1], lessThan(ys[i]), reason: '分组顺序应为 日→周→月→季→年');
    }
    // 副标题含"区间"
    expect(find.textContaining('区间 '), findsWidgets);
  });

  testWidgets('渲染核验：管理页五档分组与区间文案（中文可读）', (tester) async {
    final now = DateTime.now();
    for (final entry in {
      '日预算': BudgetPeriod.day,
      '周预算': BudgetPeriod.week,
      '月预算': BudgetPeriod.month,
      '季预算': BudgetPeriod.quarter,
      '年预算': BudgetPeriod.year,
    }.entries) {
      final c = await category(entry.key);
      await budgets.create(
        journalId: journalId,
        categoryIds: [c],
        period: entry.value,
        amount: 30000,
        periodStart: BudgetsController.anchorFor(entry.value, now),
      );
    }
    await budgets.load();

    await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: const BudgetsManagementScreen(),
      ),
      '/home/pancake/code/.tmp/render/p35_f4_groups.png',
      size: const Size(420, 980),
      dpr: 1.5,
    );
  });
}
