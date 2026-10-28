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

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十八期 F3：账单页切月必须**重新查数**（左右箭头此前只改月份不重查）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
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
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(100000000),
        ));
    final catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));

    now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month, 10);
    final lastMonth = DateTime(now.year, now.month - 1, 10);
    for (final (at, amount) in [(thisMonth, 1111), (lastMonth, 2222)]) {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: amount,
            categoryId: Value(catId),
            datetime: at,
            note: const Value('测试'),
            createdAt: at,
            updatedAt: at,
          ));
    }
    // 控制器预热（页面依赖）
    await container.read(accountsControllerProvider.notifier).load();
    await container.read(categoriesControllerProvider.notifier).load();
    await container.read(budgetsControllerProvider.notifier).load();
    await container.read(goalsControllerProvider.notifier).load();
    await container.read(transactionsControllerProvider.notifier).loadInitial();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });


  /// 等"postFrame 触发 + 异步查库 + setState"整条链路完成。
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
  }

  testWidgets('点左箭头切到上月：列表必须是上月数据（不是原来的本月）', (tester) async {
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

    // 金额同时出现在本月汇总与列表行 → 用"存在/不存在"判定
    expect(find.text('-¥11.11'), findsWidgets, reason: '初始为本月');
    expect(find.text('-¥22.22'), findsNothing);

    // 左箭头 → 上月
    final back = find.byIcon(Icons.chevron_left);
    expect(back, findsOneWidget);
    await tester.tap(back);
    await settle(tester);

    expect(find.text('-¥22.22'), findsWidgets, reason: '切月后必须显示上月数据');
    expect(find.text('-¥11.11'), findsNothing, reason: '不能残留旧月份数据');

    // 右箭头 → 回到本月
    await tester.tap(find.byIcon(Icons.chevron_right));
    await settle(tester);
    expect(find.text('-¥11.11'), findsWidgets);
    expect(find.text('-¥22.22'), findsNothing);
  });

  testWidgets('快速连续切月：只认最后一次（竞态 token）', (tester) async {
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

    // 连点两次左箭头（上月 → 上上月），不等待中间态
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.tap(find.byIcon(Icons.chevron_left));
    await settle(tester);

    // 上上月没有数据 → 空态（关键是不能显示本月或上月的行）
    expect(find.text('-¥11.11'), findsNothing);
    expect(find.text('-¥22.22'), findsNothing);
    expect(find.textContaining('暂无流水'), findsWidgets);
  });
}
