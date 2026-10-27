import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/tx_pager.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F3：keyset 分页（不重复、不遗漏、深翻页不退化）。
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
          initialBalance: const Value(1000000000),
        ));
    catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId,
          name: '餐饮',
          type: 'expense',
        ));

    // 500 条：同一毫秒内有重复时间（测 keyset 的 id 兜底），跨 2 个月
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < 500; i++) {
      final at = DateTime(2026, 9 + (i >= 250 ? 1 : 0), 1 + (i % 28), 12,
          i % 7 == 0 ? 30 : 0);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 100 + i,
        categoryId: Value(catId),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('TxPager：三页拼起来 == 全量，且无重复/无遗漏', () async {
    final pager = pagerForQuery(db, journalId: journalId, pageSize: 200);
    await pager.reset();
    expect(pager.rows.length, 200);
    expect(pager.hasMore, isTrue);

    await pager.loadMore();
    expect(pager.rows.length, 400);
    await pager.loadMore();
    expect(pager.rows.length, 500);
    expect(pager.hasMore, isFalse, reason: '第 3 页不足一页 → 没有更多');

    final ids = pager.rows.map((r) => r.id).toList();
    expect(ids.toSet().length, ids.length, reason: '不得有重复行');
    final all = await TxQueryService.query(db, journalId: journalId);
    expect(pager.rows.length, all.length, reason: '不得遗漏');
    // 严格倒序
    for (var i = 1; i < pager.rows.length; i++) {
      final a = pager.rows[i - 1].datetime;
      final b = pager.rows[i].datetime;
      expect(a.isBefore(b), isFalse);
    }
    pager.dispose();
  });

  test('同毫秒多行：keyset 用 id 兜底，跨页不重不漏', () async {
    // 只取 9 月（250 条），页大小 30 → 多页
    final pager = pagerForQuery(
      db,
      journalId: journalId,
      start: DateTime(2026, 9),
      end: DateTime(2026, 10),
      pageSize: 30,
    );
    await pager.reset();
    var guard = 0;
    while (pager.hasMore && guard++ < 50) {
      await pager.loadMore();
    }
    expect(pager.rows.length, 250);
    final ids = pager.rows.map((r) => r.id).toList();
    expect(ids.toSet().length, ids.length);
    pager.dispose();
  });

  test('月查询只含本月（分页条件不串月）', () async {
    final sep = await TxQueryService.byMonth(
        db, journalId: journalId, month: DateTime(2026, 9), limit: 1000);
    expect(sep.every((t) => t.datetime.month == 9), isTrue);
  });

  test('按月分页首屏 200 条（账单页口径）', () async {
    final first = await TxQueryService.byMonth(
        db, journalId: journalId, month: DateTime(2026, 10), limit: 200);
    expect(first.length, 200);
    expect(first.first.datetime.month, 10);
  });
}
