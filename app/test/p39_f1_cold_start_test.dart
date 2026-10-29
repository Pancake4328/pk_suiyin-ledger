import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/goals/goals_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_startup.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十九期 F1：冷启动时序 —— 页面先建、journals 后加载完，也要**自动**出数（不用下拉刷新）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catId;
  late DateTime now;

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
    // 注意：这里**不**提前 journals.load()，模拟冷启动"页面先建、数据后到"。
    now = DateTime.now();
    journalId = (await db.select(db.journals).get()).first.id;
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(100000000),
        ));
    catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    final at = DateTime(now.year, now.month, 10);
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: 1111,
          categoryId: Value(catId),
          datetime: at,
          createdAt: at,
          updatedAt: at,
        ));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
  }

  testWidgets('冷启动：页面先建（账本尚未加载）→ 加载完成后自动出数，无需刷新', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // ① 冷启动首帧：journals 为空 → 账单页应显示"加载中"，而不是"暂无流水"
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LedgerScreen())),
      ),
    );
    await tester.pump();
    expect(find.textContaining('暂无流水'), findsNothing,
        reason: '冷启动未就绪时不应显示空态（此前会显示空列表，像"没加载"）');

    // ② 模拟主壳首载：journals/accounts/... 依次加载
    await container.read(journalsControllerProvider.notifier).load();
    await container.read(accountsControllerProvider.notifier).load();
    await container.read(categoriesControllerProvider.notifier).load();
    await container.read(budgetsControllerProvider.notifier).load();
    await container.read(goalsControllerProvider.notifier).load();
    await container.read(transactionsControllerProvider.notifier).loadInitial();
    container.read(appStartupProvider.notifier).state = AppStartupState.ready;

    // ③ 不做任何用户操作（无下拉刷新）→ 应自动出现当月流水
    await settle(tester);
    expect(find.text('-¥11.11'), findsWidgets,
        reason: '账本就绪后必须自动加载当月数据（不再需要下拉刷新）');
  });

  testWidgets('启动就绪信号到达时也会补加载（不依赖 journals 监听）', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 先把 journals 加载好，但页面在 ready 之前仍可能查不到（模拟时序交错）
    await container.read(journalsControllerProvider.notifier).load();
    await container.read(accountsControllerProvider.notifier).load();
    await container.read(categoriesControllerProvider.notifier).load();
    await container.read(budgetsControllerProvider.notifier).load();
    await container.read(goalsControllerProvider.notifier).load();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LedgerScreen())),
      ),
    );
    await tester.pump();
    // 页面首查可能已成功；这里断言 ready 后数据一定在
    container.read(appStartupProvider.notifier).state = AppStartupState.ready;
    await settle(tester);
    expect(find.text('-¥11.11'), findsWidgets);
  });
}
