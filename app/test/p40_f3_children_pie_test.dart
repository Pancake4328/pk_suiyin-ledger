import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/category_children_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/labeled_pie_chart.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 四十期 F3：二级分类总览的图表改为「洞察页同款饼图」（不再是双柱环比图）。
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('u', 'pw');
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
    breakfastId =
        (await cats.create(journalId: journalId, name: '早餐', type: 'expense', parentId: foodId))
            .id;
    lunchId = (await cats.create(journalId: journalId, name: '午餐', type: 'expense', parentId: foodId))
        .id;

    final tx = container.read(transactionsControllerProvider.notifier);
    Future<void> add(int cat, int amount, DateTime at) => tx.add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: amount,
          categoryId: cat,
          datetime: at,
        );
    // 本期：早餐 100、午餐 200、直接记在餐饮 50
    await add(breakfastId, 10000, DateTime(2026, 10, 5));
    await add(lunchId, 20000, DateTime(2026, 10, 6));
    await add(foodId, 5000, DateTime(2026, 10, 7));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 3200);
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
  }

  testWidgets('图表为饼图（洞察页同款），不再是柱状图', (tester) async {
    await pumpPage(tester);
    expect(find.byType(LabeledPieChart), findsOneWidget, reason: '应使用洞察页同款饼图');
    expect(find.byType(BarChart), findsNothing, reason: '不应再有柱状图');
    expect(find.text('二级分类占比（本期）'), findsOneWidget);
    expect(find.textContaining('与洞察页同一饼图样式'), findsOneWidget);
  });

  testWidgets('饼图口径 = 本期金额（早餐 100 / 午餐 200 / 未归入 50）', (tester) async {
    await pumpPage(tester);
    // 明细行仍显示本期/上期金额与环比
    expect(find.textContaining('本期 ¥100.00'), findsWidgets);
    expect(find.textContaining('本期 ¥200.00'), findsWidgets);
    expect(find.textContaining('本期 ¥50.00'), findsWidgets);
    // 饼图组件存在且扇区数据来自本期（至少 3 个扇区：早餐/午餐/未归入）
    final pie = tester.widget<LabeledPieChart>(find.byType(LabeledPieChart));
    expect(pie.data.length, 3);
    final total = pie.data.fold<double>(0, (s, e) => s + e.value);
    expect(total, 35000, reason: '100+200+50 = 350 元（35000 分）');
  });

  testWidgets('渲染核验：二级分类饼图（中文可读）', (tester) async {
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
      '/home/pancake/code/.tmp/render/p40_f3_pie.png',
      size: const Size(420, 1100),
      dpr: 1.5,
    );
  });
}
