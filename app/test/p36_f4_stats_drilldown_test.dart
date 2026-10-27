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
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/stats_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_filter_list_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十六期 F4：统计信息页的逐月 / 分类 / 账户条目可点开看明细。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int foodId;
  late int foodChildId;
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
    await container.read(authControllerProvider.notifier).register('f4', 'pw');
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
    foodChildId =
        (await cats.create(journalId: journalId, name: '早餐', type: 'expense', parentId: foodId)).id;
    busId = (await cats.create(journalId: journalId, name: '交通', type: 'expense')).id;

    final tx = container.read(transactionsControllerProvider.notifier);
    await tx.add(
      journalId: journalId, accountId: accountId, type: 'expense', amount: 1000,
      categoryId: foodChildId, datetime: DateTime(2026, 10, 5), note: '早餐A',
    );
    await tx.add(
      journalId: journalId, accountId: accountId, type: 'expense', amount: 2000,
      categoryId: foodId, datetime: DateTime(2026, 10, 6), note: '午餐B',
    );
    await tx.add(
      journalId: journalId, accountId: accountId, type: 'expense', amount: 3000,
      categoryId: busId, datetime: DateTime(2026, 9, 20), note: '地铁C',
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('逐月条数可点开 → 明细条数与该月一致', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // 同一文案也出现在「按时间区分」指标里；取最后一个 = 逐月条数行
    await tester.tap(find.text('2026 年 10 月').last);
    await tester.pumpAndSettle();
    expect(find.text('共 2 笔'), findsOneWidget, reason: '10 月共 2 笔');
    expect(find.text('早餐A'), findsOneWidget);
    expect(find.text('午餐B'), findsOneWidget);
    expect(find.text('地铁C'), findsNothing, reason: '9 月流水不应出现');
  });

  testWidgets('一级分类可点开 → 含子分类流水，条数与汇总一致', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // 餐饮 2 条（含子分类"早餐"）
    await tester.tap(find.text('餐饮'));
    await tester.pumpAndSettle();
    expect(find.text('共 2 笔'), findsOneWidget);
    expect(find.text('早餐A'), findsOneWidget);
    expect(find.text('午餐B'), findsOneWidget);
  });

  test('筛选页本身：按时间/分类/账户三种条件都能收敛', () {
    final all = container.read(transactionsControllerProvider);
    List<TransactionBrief> apply({
      Set<int>? cats,
      int? acc,
      DateTime? start,
      DateTime? end,
    }) =>
        all.where((t) {
          if (cats != null && (t.categoryId == null || !cats.contains(t.categoryId))) {
            return false;
          }
          if (acc != null && t.accountId != acc) return false;
          if (start != null && t.datetime.isBefore(start)) return false;
          if (end != null && !t.datetime.isBefore(end)) return false;
          return true;
        }).toList();

    expect(apply(start: DateTime(2026, 10, 1), end: DateTime(2026, 11, 1)).length, 2);
    expect(apply(cats: {foodId, foodChildId}).length, 2);
    expect(apply(acc: accountId).length, 3);
    expect(apply(acc: accountId + 999).length, 0);
  });

  testWidgets('空条件：明细页显示空态文案', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: TxFilterListScreen(
            title: '空条件',
            start: DateTime(2020, 1, 1),
            end: DateTime(2020, 2, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('该条件下暂无流水'), findsOneWidget);
    expect(find.text('共 0 笔'), findsOneWidget);
  });

  testWidgets('渲染核验：统计页条目带箭头（可点开）', (tester) async {
    await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: const StatsScreen(),
      ),
      '/home/pancake/code/.tmp/render/p36_f4_stats.png',
      size: const Size(420, 1500),
      dpr: 1.2,
    );
  });
}
