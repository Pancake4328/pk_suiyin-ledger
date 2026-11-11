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
import 'package:suiyin_ledger/src/features/settings/stats_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/reports/reports_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/data_revision.dart';
import 'package:suiyin_ledger/src/shared/report_cache.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 四十期 F1：数据变更通知 —— 记账/编辑/删除/开屏生成后，自缓存页自动刷新。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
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
    catId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(journalId: journalId, name: '餐饮', type: 'expense'))
        .id;
    await container.read(budgetsControllerProvider.notifier).load();
    await container.read(goalsControllerProvider.notifier).load();
    await container.read(categoriesControllerProvider.notifier).load();
    await container.read(transactionsControllerProvider.notifier).loadInitial();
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

  Future<void> addTx(int amount, {String note = ''}) async {
    await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: amount,
          categoryId: catId,
          datetime: DateTime.now(),
          note: note,
        );
  }

  test('controller 写操作后 revision 自增', () async {
    final before = container.read(dataRevisionProvider);
    final tx = await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: 1000,
          categoryId: catId,
          datetime: DateTime.now(),
        );
    expect(container.read(dataRevisionProvider), before + 1, reason: 'add 应广播');
    await container.read(transactionsControllerProvider.notifier).update(tx.id, amount: 2000);
    expect(container.read(dataRevisionProvider), before + 2, reason: 'update 应广播');
    await container.read(transactionsControllerProvider.notifier).delete(tx.id);
    expect(container.read(dataRevisionProvider), before + 3, reason: 'delete 应广播');
  });

  test('failed write 不广播（余额不足）', () async {
    final before = container.read(dataRevisionProvider);
    await expectLater(
      container.read(transactionsControllerProvider.notifier).add(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 999999999999,
            categoryId: catId,
            datetime: DateTime.now(),
          ),
      throwsA(anything),
    );
    expect(container.read(dataRevisionProvider), before, reason: '失败不得广播');
  });

  test('fullHistoryTransactionsProvider 在 revision 后重查（账户详情/净值/资产）', () async {
    final first = await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(first.length, 0);
    await addTx(1111);
    // 重新读（provider 因 watch revision 已失效 → 重新查询）
    final second = await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(second.length, 1, reason: '变更后缓存必须失效');
    expect(second.first.amount, 1111);
  });

  testWidgets('洞察页 reportCache 在 revision 后被清空', (tester) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ReportsScreen(initialMonth: DateTime(2026, 1)),
        ),
      ),
    );
    await settle(tester);

    reportCache['test-key'] = 1;
    container.read(dataRevisionProvider.notifier).bump();
    await settle(tester);
    expect(reportCache, isEmpty, reason: '数据变更后洞察页应清空报表缓存');
  });

  testWidgets('账单页：新增一笔后自动出现（无需下拉刷新）', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LedgerScreen())),
      ),
    );
    await settle(tester);
    expect(find.text('本月暂无流水'), findsOneWidget, reason: '初始确实为空');

    await addTx(2222, note: '自动刷新验证');
    await settle(tester);
    expect(find.text('本月暂无流水'), findsNothing, reason: '新增后不应再显示空态');
    expect(find.textContaining('22.22'), findsWidgets, reason: '新增后账单页应自动出现该笔');
  });

  testWidgets('统计页：新增一笔后数字自动更新', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await settle(tester);
    expect(find.text('统计信息'), findsWidgets);

    await addTx(3333);
    await settle(tester);
    // 快照重载后会出现"按时间区分/逐月条数"等有数据区块
    expect(find.textContaining('2026 年'), findsWidgets,
        reason: '统计页应在数据变更后自动重载快照（出现年月分组）');
  });

  testWidgets('账单页：revision 广播（模拟开屏周期生成）后自动显示新数据', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LedgerScreen())),
      ),
    );
    await settle(tester);

    // 模拟"开屏后台周期生成"：直接写库 + 广播（等价于 main_shell 生成后 bump）
    final now = DateTime.now();
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: 4444,
          categoryId: Value(catId),
          datetime: now,
          note: const Value('周期生成'),
          createdAt: now,
          updatedAt: now,
        ));
    container.read(dataRevisionProvider.notifier).bump();
    await settle(tester);
    expect(find.textContaining('44.44'), findsWidgets,
        reason: '开屏生成的数据应自动出现在账单页');
  });
}
