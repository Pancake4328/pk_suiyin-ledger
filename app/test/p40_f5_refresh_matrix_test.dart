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
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/goals/goals_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/category_children_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_filter_list_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 四十期 F5：「变更 → 刷新」矩阵 + 批量路径打点回归锁。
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

  Future<int> addTx(int amount, {DateTime? at}) async {
    final tx = await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: amount,
          categoryId: catId,
          datetime: at ?? DateTime.now(),
        );
    return tx.id;
  }

  testWidgets('矩阵：账单页 新增/编辑/删除 均自动刷新', (tester) async {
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

    final id = await addTx(1111);
    await settle(tester);
    expect(find.textContaining('11.11'), findsWidgets, reason: '新增后应刷新');

    await container.read(transactionsControllerProvider.notifier).update(id, amount: 2222);
    await settle(tester);
    expect(find.textContaining('22.22'), findsWidgets, reason: '编辑后应刷新');
    expect(find.textContaining('11.11'), findsNothing, reason: '编辑后旧金额不应残留');

    await container.read(transactionsControllerProvider.notifier).delete(id);
    await settle(tester);
    expect(find.text('本月暂无流水'), findsOneWidget, reason: '删除后应回到空态');
  });

  testWidgets('矩阵：统计下钻页（分类流水）变更后自动刷新', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: TxFilterListScreen(
            title: '餐饮流水',
            categoryIds: {catId},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('共 0 笔'), findsOneWidget);

    await addTx(3333);
    await settle(tester);
    expect(find.text('共 1 笔'), findsOneWidget, reason: '下钻页变更后应自动重查');
  });

  testWidgets('矩阵：二级分类饼图变更后自动刷新', (tester) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: CategoryChildrenScreen(
            topCategoryId: catId,
            name: '餐饮',
            icon: '🍜',
            type: 'expense',
            start: DateTime.now().subtract(const Duration(days: 3)),
            end: DateTime.now().add(const Duration(days: 1)),
          ),
        ),
      ),
    );
    await settle(tester);
    await addTx(4444);
    await settle(tester);
    expect(find.textContaining('本期 ¥44.44'), findsWidgets,
        reason: '饼图/明细变更后应自动刷新');
  });

  test('矩阵：账户/资产共用的全历史 provider 在 update/delete 后失效', () async {
    final id = await addTx(5555);
    final after1 = await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(after1.length, 1);
    await container.read(transactionsControllerProvider.notifier).update(id, amount: 6666);
    final after2 = await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(after2.single.amount, 6666, reason: '编辑后 provider 必须重查');
    await container.read(transactionsControllerProvider.notifier).delete(id);
    final after3 = await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(after3, isEmpty, reason: '删除后 provider 必须重查');
  });

  test('回归锁：批量/后台写库路径都必须广播 dataRevision', () {
    const mustBump = <String, String>{
      'lib/src/features/shell/main_shell.dart': '开屏周期生成',
      'lib/src/features/settings/recurrence_management_screen.dart': '周期规则页生成/补齐',
      'lib/src/features/import_export/import_panel.dart': 'CSV 导入',
      'lib/src/features/import_export/alipay_import_panel.dart': '支付宝导入',
      'lib/src/features/import_export/wechat_import_panel.dart': '微信导入',
      'lib/src/features/import_export/excel_import_panel.dart': 'Excel 导入',
      'lib/src/features/settings/backup_page.dart': '备份恢复',
      'lib/src/features/settings/settings_screen.dart': '清库',
      'lib/src/features/transactions/transactions_controller.dart': '记账/编辑/删除/转账',
    };
    for (final e in mustBump.entries) {
      final src = File(e.key).readAsStringSync();
      expect(src.contains('dataRevisionProvider.notifier).bump()'), isTrue,
          reason: '${e.value} 路径缺少 dataRevision 广播（${e.key}）');
    }
  });

  test('回归锁：fullHistory provider 必须跟随 revision 失效', () {
    final src = File('lib/src/features/transactions/transactions_providers.dart')
        .readAsStringSync();
    expect(src.contains('ref.watch(dataRevisionProvider)'), isTrue,
        reason: '全历史 provider 未接 revision，账户详情/净值/资产会显示旧数据');
  });
}
