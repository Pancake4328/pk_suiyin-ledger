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
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/ui/tag_pill.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十六期 F1：分类预算的占用提示（同周期已被占用的分类灰显不可选）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late BudgetsController budgets;
  late int catA;
  late int catB;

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
    await container.read(authControllerProvider.notifier).register('f1', 'pw');
    await container.read(journalsControllerProvider.notifier).load();
    journalId = container.read(journalsControllerProvider.notifier).currentJournalId!;
    budgets = container.read(budgetsControllerProvider.notifier);
    final cats = container.read(categoriesControllerProvider.notifier);
    catA = (await cats.create(journalId: journalId, name: '餐饮', type: 'expense')).id;
    catB = (await cats.create(journalId: journalId, name: '交通', type: 'expense')).id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  BudgetBrief brief({
    required int id,
    required BudgetPeriod period,
    required List<int> cats,
    bool overall = false,
  }) =>
      BudgetBrief(
        id: id,
        journalId: 1,
        categoryIds: cats,
        categoryName: overall ? '账本整体' : 'x',
        period: period,
        amount: 1000,
        periodStart: DateTime(2026, 10, 1),
        recurring: true,
        sort: 0,
      );

  group('占用集合（纯函数）', () {
    test('同周期其它预算的分类计入；排除自身；跨周期不影响（D1=A）', () {
      final list = [
        brief(id: 1, period: BudgetPeriod.month, cats: [catA]),
        brief(id: 2, period: BudgetPeriod.month, cats: [catB]),
        brief(id: 3, period: BudgetPeriod.week, cats: [catA]),
        brief(id: 4, period: BudgetPeriod.month, cats: const [], overall: true),
      ];
      final month = BudgetsController.occupiedCategoryIds(list,
          period: BudgetPeriod.month);
      expect(month, {catA, catB});
      // 编辑 id=1 自身 → 不再占用 catA
      final self = BudgetsController.occupiedCategoryIds(list,
          period: BudgetPeriod.month, excludeBudgetId: 1);
      expect(self, {catB});
      // 周周期：只有周预算的 catA
      expect(BudgetsController.occupiedCategoryIds(list, period: BudgetPeriod.week),
          {catA});
      // 整体预算不占用分类
      expect(BudgetsController.occupiedCategoryIds(
          [brief(id: 9, period: BudgetPeriod.month, cats: const [], overall: true)],
          period: BudgetPeriod.month), isEmpty);
      // occupantOf 能指名占用者
      expect(
        BudgetsController.occupantOf(list,
                period: BudgetPeriod.month, categoryId: catB)
            ?.id,
        2,
      );
    });
  });

  group('表单灰显', () {
    Future<void> pumpNew(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BudgetEditScreen()),
        ),
      );
      await tester.pumpAndSettle();
      // 切到"按分类"
      await tester.tap(find.text('按分类'));
      await tester.pumpAndSettle();
    }

    testWidgets('已被月份预算占用的分类灰显不可点，并给出说明', (tester) async {
      await budgets.create(
        journalId: journalId,
        categoryIds: [catA],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();

      await pumpNew(tester);

      final pills = tester
          .widgetList<TagPill>(find.byType(TagPill))
          .where((p) => p.label == '餐饮' || p.label == '交通')
          .toList();
      final rice = pills.firstWhere((p) => p.label == '餐饮');
      final bus = pills.firstWhere((p) => p.label == '交通');
      expect(rice.enabled, isFalse, reason: '已占用分类应为禁用态');
      expect(bus.enabled, isTrue, reason: '未占用分类可选');
      expect(find.textContaining('已被同周期的其它预算占用'), findsOneWidget);
    });

    testWidgets('编辑该预算时，自己的分类仍可选（排除自身）', (tester) async {
      final id = await budgets.create(
        journalId: journalId,
        categoryIds: [catA],
        period: BudgetPeriod.month,
        amount: 10000,
      );
      await budgets.load();
      final editing = budgets.state.firstWhere((b) => b.id == id);

      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: BudgetEditScreen(budget: editing)),
        ),
      );
      await tester.pumpAndSettle();

      final rice = tester
          .widgetList<TagPill>(find.byType(TagPill))
          .firstWhere((p) => p.label == '餐饮');
      expect(rice.enabled, isTrue, reason: '编辑自身时不应灰显');
      expect(rice.selected, isTrue);
    });
  });

  testWidgets('渲染核验：占用分类灰显 + 提示文案（中文可读）', (tester) async {
    await budgets.create(
      journalId: journalId,
      categoryIds: [catA],
      period: BudgetPeriod.month,
      amount: 10000,
    );
    await budgets.load();

    await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: const BudgetEditScreen(),
      ),
      '/home/pancake/code/.tmp/render/p36_f1_occupied.png',
      size: const Size(420, 760),
      dpr: 1.5,
      afterPump: () async {
        await tester.tap(find.text('按分类'));
        await tester.pumpAndSettle();
      },
    );
  });
}
