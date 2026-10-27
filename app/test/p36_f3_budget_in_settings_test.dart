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
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/settings_screen.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十六期 F3：预算管理加入设置 + 切换账本时预算跟着切。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;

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
    await container.read(authControllerProvider.notifier).register('f3', 'pw');
    await container.read(journalsControllerProvider.notifier).load();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('设置 → 数据 含「预算管理」，可点开', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('预算管理'), findsOneWidget);
    await tester.tap(find.text('预算管理'));
    await tester.pumpAndSettle();
    expect(find.text('新建预算'), findsOneWidget, reason: '已进入预算管理页（FAB 可见）');
    expect(find.textContaining('预算管理'), findsWidgets);
  });

  test('切换账本后预算集合跟着切（含已打开页面可感知）', () async {
    final journals = container.read(journalsControllerProvider.notifier);
    final budgets = container.read(budgetsControllerProvider.notifier);
    final j1 = journals.currentJournalId!;
    // 账本 1 建一条整体预算
    await budgets.create(journalId: j1, period: BudgetPeriod.month, amount: 100000);
    await budgets.load();
    expect(budgets.state.length, 1);

    // 新建账本 2 并切换过去
    final jc = container.read(journalsControllerProvider.notifier);
    final j2 = (await jc.create('第二个账本', icon: '📗')).id;
    final beforeState = container.read(journalsControllerProvider);
    jc.setCurrentJournal(j2);
    // 三十六期 F3：setCurrentJournal 会换 state identity，监听者可感知
    expect(identical(beforeState, container.read(journalsControllerProvider)), isFalse,
        reason: '切换账本应触发 state 变化，供页面监听刷新');

    // 模拟各入口的显式 reload（抽屉/账本管理页都会调）
    await budgets.load();
    expect(budgets.state, isEmpty, reason: '账本 2 没有预算');

    // 切回账本 1 → 预算回来
    jc.setCurrentJournal(j1);
    await budgets.load();
    expect(budgets.state.length, 1);
  });
}
