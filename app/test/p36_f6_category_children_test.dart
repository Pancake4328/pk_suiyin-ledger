import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/category_children_screen.dart';
import 'package:suiyin_ledger/src/features/reports/category_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/category_children_aggregator.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十六期 F6：一级分类点开 → 二级分类环比卡与环比图。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int foodId;
  late int breakfastId;
  late int lunchId;
  late int busId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('f6', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.load();
    accountId = (await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      initialBalance: 100000000,
    )).id;
    final cats = container.read(categoriesControllerProvider.notifier);
    foodId = (await cats.create(journalId: journalId, name: '餐饮', type: 'expense')).id;
    breakfastId = (await cats.create(
            journalId: journalId, name: '早餐', type: 'expense', parentId: foodId))
        .id;
    lunchId = (await cats.create(
            journalId: journalId, name: '午餐', type: 'expense', parentId: foodId))
        .id;
    busId = (await cats.create(journalId: journalId, name: '交通', type: 'expense')).id;

    final tx = container.read(transactionsControllerProvider.notifier);
    Future<void> add(int category, int amount, DateTime at) => tx.add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: amount,
          categoryId: category,
          datetime: at,
        );
    // 本期（2026-10）：早餐 100，午餐 200，直接在"餐饮"上记 50
    await add(breakfastId, 10000, DateTime(2026, 10, 5));
    await add(lunchId, 20000, DateTime(2026, 10, 6));
    await add(foodId, 5000, DateTime(2026, 10, 7));
    // 上期（2026-09）：早餐 100（持平），午餐 100（+100%）
    await add(breakfastId, 10000, DateTime(2026, 9, 5));
    await add(lunchId, 10000, DateTime(2026, 9, 6));
    // 其他一级分类，不应计入
    await add(busId, 99000, DateTime(2026, 10, 8));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('聚合口径：子分类含后代、子分类外单列、只统计本一级分类、环比正确', () {
    final txs = container.read(transactionsControllerProvider);
    final cats = container.read(categoriesControllerProvider);
    final parentOf = <int, int?>{};
    final names = <int, String>{};
    void walk(List<CategoryNode> list) {
      for (final n in list) {
        parentOf[n.category.id] = n.category.parentId;
        names[n.category.id] = n.category.name;
        walk(n.children);
      }
    }

    walk(cats);

    final rows = CategoryChildrenAggregator.sumByChild(
      txs: txs,
      topCategoryId: foodId,
      parentOf: parentOf,
      names: names,
      start: DateTime(2026, 10, 1),
      end: DateTime(2026, 11, 1),
      prevStart: DateTime(2026, 9, 1),
      prevEnd: DateTime(2026, 10, 1),
      type: 'expense',
    );
    final byName = {for (final r in rows) r.name: r};
    expect(byName['早餐']!.current, 10000);
    expect(byName['早餐']!.previous, 10000);
    expect(byName['早餐']!.changeRatio, 0);
    expect(byName['午餐']!.current, 20000);
    expect(byName['午餐']!.previous, 10000);
    expect(byName['午餐']!.changeRatio, 1.0);
    expect(byName['未归入子分类']!.current, 5000, reason: '直接记在一级分类上的部分');
    expect(byName.containsKey('交通'), isFalse, reason: '其他一级分类不应出现');
  });

  testWidgets('二级总览页：合计、环比徽标、二级分类明细与图都可渲染', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: CategoryChildrenScreen(
            topCategoryId: foodId,
            name: '餐饮',
            icon: '🍜',
            type: 'expense',
            start: DateTime(2026, 10, 1),
            end: DateTime(2026, 11, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('餐饮'), findsWidgets);
    expect(find.text('本期合计'), findsOneWidget);
    // 四十期 F3：图表改为饼图后，合计金额会同时出现在「本期合计」与饼图汇总处
    expect(find.textContaining('¥350.00'), findsWidgets, reason: '100+200+50');
    expect(find.textContaining('上期 ¥200.00'), findsOneWidget);
    expect(find.text('早餐'), findsWidgets);
    expect(find.text('午餐'), findsWidgets);
    expect(find.text('未归入子分类'), findsWidgets);
    // 环比徽标：午餐 +100%
    expect(find.textContaining('↑100%'), findsOneWidget);
    // 点击"早餐"进流水
    await tester.tap(find.text('早餐').last);
    await tester.pumpAndSettle();
    expect(find.byType(CategoryTransactionsScreen), findsOneWidget,
        reason: '点二级分类应进入该子分类的流水明细');
    expect(find.text('2026-10-05'), findsOneWidget, reason: '明细包含本期该笔');
  });

  testWidgets('渲染核验：二级分类总览（四十期起为饼图）', (tester) async {
    await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: CategoryChildrenScreen(
          topCategoryId: foodId,
          name: '餐饮',
          icon: '🍜',
          type: 'expense',
          start: DateTime(2026, 10, 1),
          end: DateTime(2026, 11, 1),
        ),
      ),
      '/home/pancake/code/.tmp/render/p36_f6_children.png',
      size: const Size(420, 1000),
      dpr: 1.5,
    );
  });
}
