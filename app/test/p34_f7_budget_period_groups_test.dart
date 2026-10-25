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
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PlatformPathProviderForTest {}

class PlatformPathProviderForTest extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十四期 F7（D9=B）：预算管理页按周期分组（月 → 季 → 年）+ 组内排序；
/// 已结束的非循环预算进「历史预算」（D2=C）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late JournalsController journals;
  late CategoriesController categories;
  late BudgetsController budgets;
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('f7', 'pw');
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    budgets = container.read(budgetsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> category(String name) async =>
      (await categories.create(journalId: journalId, name: name, type: 'expense')).id;

  group('分组基址与组内序号（单一 sort 列表达分组）', () {
    test('周期基址：月 0 / 季 1000 / 年 2000', () {
      expect(BudgetsController.sortBaseFor(BudgetPeriod.month), 0);
      expect(BudgetsController.sortBaseFor(BudgetPeriod.quarter), 1000);
      expect(BudgetsController.sortBaseFor(BudgetPeriod.year), 2000);
    });

    test('新建预算落在各自分组末尾（互不覆盖基址）', () async {
      final c1 = await category('餐饮');
      final c2 = await category('交通');
      final c3 = await category('房租');
      await budgets.create(journalId: journalId, categoryIds: [c1], period: BudgetPeriod.month, amount: 10000);
      await budgets.create(journalId: journalId, categoryIds: [c2], period: BudgetPeriod.month, amount: 20000);
      await budgets.create(journalId: journalId, categoryIds: [c3], period: BudgetPeriod.quarter, amount: 30000);
      await budgets.load();

      final byPeriod = BudgetsController.groupedByPeriod(budgets.state);
      expect(byPeriod[BudgetPeriod.month]!.map((b) => b.sort), [0, 1]);
      expect(byPeriod[BudgetPeriod.quarter]!.map((b) => b.sort), [1000]);
    });

    test('组内重排只改动该组 sort，其它组不受影响', () async {
      final c1 = await category('A');
      final c2 = await category('B');
      final c3 = await category('C');
      final a = await budgets.create(journalId: journalId, categoryIds: [c1], period: BudgetPeriod.month, amount: 100);
      final b = await budgets.create(journalId: journalId, categoryIds: [c2], period: BudgetPeriod.month, amount: 200);
      final c = await budgets.create(journalId: journalId, categoryIds: [c3], period: BudgetPeriod.year, amount: 300);
      await budgets.load();

      // 月组内把 b 移到首位
      await budgets.reorderWithinPeriod([b, a], BudgetPeriod.month);
      await budgets.load();
      final byPeriod = BudgetsController.groupedByPeriod(budgets.state);
      expect(byPeriod[BudgetPeriod.month]!.map((e) => e.id), [b, a]);
      expect(byPeriod[BudgetPeriod.month]!.map((e) => e.sort), [0, 1]);
      expect(byPeriod[BudgetPeriod.year]!.single.id, c);
      expect(byPeriod[BudgetPeriod.year]!.single.sort, 2000, reason: '其它组 sort 不变');
    });

    test('旧 reorder 入口按各自分组落基址（单周期行为与旧实现一致）', () async {
      final c1 = await category('X');
      final c2 = await category('Y');
      final a = await budgets.create(journalId: journalId, categoryIds: [c1], period: BudgetPeriod.month, amount: 100);
      final b = await budgets.create(journalId: journalId, categoryIds: [c2], period: BudgetPeriod.month, amount: 200);
      await budgets.reorder([b, a]);
      await budgets.load();
      final ordered = BudgetsController.orderedForDisplay(budgets.state);
      expect(ordered.map((e) => e.id), [b, a], reason: '展示顺序 = 传入顺序');
      expect(ordered.map((e) => e.sort), [0, 1], reason: '单周期组基址 0 起连续编号');
    });
  });

  group('管理页渲染：分组标题 + 历史预算', () {
    testWidgets('月/季/年三组标题与历史预算分组同时可见', (tester) async {
      final c1 = await category('餐饮');
      final c2 = await category('交通');
      final c3 = await category('房租');
      final c4 = await category('旅行');
      await budgets.create(journalId: journalId, categoryIds: [c1], period: BudgetPeriod.month, amount: 10000);
      await budgets.create(journalId: journalId, categoryIds: [c2], period: BudgetPeriod.quarter, amount: 20000);
      await budgets.create(journalId: journalId, categoryIds: [c3], period: BudgetPeriod.year, amount: 30000);
      // 已结束的非循环预算
      await budgets.create(
        journalId: journalId,
        categoryIds: [c4],
        period: BudgetPeriod.month,
        amount: 5000,
        recurring: false,
        periodStart: DateTime(2026, 1, 10),
        endDate: DateTime(2026, 2, 9),
      );
      await budgets.load();

      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BudgetsManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('分类预算 · 月'), findsOneWidget);
      expect(find.text('分类预算 · 季'), findsOneWidget);
      expect(find.text('分类预算 · 年'), findsOneWidget);
      expect(find.text('历史预算（1）'), findsOneWidget);
      expect(find.text('旅行（已结束）'), findsOneWidget);

      // 组内顺序：月组只有条，季、年组标题自上而下
      final yMonth = tester.getTopLeft(find.text('分类预算 · 月')).dy;
      final yQuarter = tester.getTopLeft(find.text('分类预算 · 季')).dy;
      final yYear = tester.getTopLeft(find.text('分类预算 · 年')).dy;
      expect(yMonth, lessThan(yQuarter));
      expect(yQuarter, lessThan(yYear));
    });
  });
}
