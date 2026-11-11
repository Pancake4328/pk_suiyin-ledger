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
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/stats_screen.dart';
import 'package:suiyin_ledger/src/features/settings/stats_service.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 四十期 F4：统计「未分类」口径与下钻一致（null 分类 + 已删除分类、不限类型）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int existingCatId;
  final now = DateTime(2026, 5, 10);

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
    existingCatId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(journalId: journalId, name: '餐饮', type: 'expense'))
        .id;

    Future<void> insertRaw({
      int? categoryId,
      String type = 'expense',
      int amount = 1000,
    }) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              journalId: journalId,
              accountId: accountId,
              type: type,
              amount: amount,
              categoryId: Value(categoryId),
              datetime: now,
              createdAt: now,
              updatedAt: now,
            ));

    // ① 正常分类 ② null 分类（调账） ③ 已删除分类（id=99999，不存在）
    await insertRaw(categoryId: existingCatId);
    await insertRaw(categoryId: null, type: 'adjust', amount: 500);
    await insertRaw(categoryId: null, type: 'income', amount: 700);
    await insertRaw(categoryId: 99999, type: 'expense', amount: 900);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('统计 count == 下钻条数（null 分类 + 已删除分类，不限类型）', () async {
    final snapshot = await StatsService(db).load(journalId: journalId, now: now);
    expect(snapshot.uncategorizedCount, 3,
        reason: 'null 分类 2 条 + 已删除分类 1 条');

    final knownIds = {existingCatId};
    final rows = await TxQueryService.query(
      db,
      journalId: journalId,
      onlyUncategorized: true,
      knownCategoryIds: knownIds,
    );
    expect(rows.length, snapshot.uncategorizedCount,
        reason: '点进去的列表条数必须与统计数字一致');
  });

  test('不含已删除分类判定时只返回 null 分类（旧行为对照）', () async {
    final rows = await TxQueryService.query(
      db,
      journalId: journalId,
      onlyUncategorized: true,
    );
    expect(rows.length, 2, reason: '不传现存分类集合时仅 null 分类');
  });

  testWidgets('统计页点「未分类」→ 列表 3 条，含已删除分类的兜底名', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();

    expect(find.text('未分类'), findsOneWidget);
    await tester.tap(find.text('未分类'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();

    expect(find.text('共 3 笔'), findsOneWidget, reason: '列表条数应与统计数字一致');
    expect(find.text('已删除分类'), findsOneWidget, reason: '已删除分类有兜底名');
  });
}
