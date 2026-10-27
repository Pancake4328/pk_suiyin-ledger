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
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F2：首屏按需加载（不再一次性把全部流水读进内存）。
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
    final uid = (await db.select(db.users).get()).first.id;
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
    expect(uid, greaterThan(0));

    // 造 400 条历史（2022-01 ~ 2024-04，每月 20 条）+ 5 条 2026-10（当月）
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < 400; i++) {
      final at = DateTime(2022, 1 + (i ~/ 20), 1 + (i % 20), 12);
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
    for (var i = 0; i < 5; i++) {
      final at = DateTime(2026, 10, 1 + i, 12);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 1000 + i,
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

  test('loadInitial：只加载"最近 300 条 ∪ 当月"，不再全量 405 条', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    await c.loadInitial(limit: 300, now: DateTime(2026, 10, 15));
    final state = container.read(transactionsControllerProvider);

    expect(state.length, lessThan(405), reason: '不应再一次性加载全部流水');
    // 最近 300 条已包含当月 5 条 → 并集仍是 300
    expect(state.length, 300, reason: '最近 300 条 ∪ 当月（当月已被包含，去重后 300）');
    // 倒序：最新在最前
    for (var i = 1; i < state.length; i++) {
      expect(
        state[i - 1].datetime.isBefore(state[i].datetime),
        isFalse,
        reason: '必须按时间倒序',
      );
    }
    // 当月 5 条都在
    final thisMonth =
        state.where((t) => t.datetime.year == 2026 && t.datetime.month == 10);
    expect(thisMonth.length, 5);
    // 最老的历史行未进内存（最近 300 条覆盖不到 2022 年初）
    expect(state.any((t) => t.datetime.year == 2022 && t.datetime.month <= 3),
        isFalse, reason: '2022 年初的行不应出现在首屏内存里');
    // 但数据库里仍然在（按需可查）
    final all = await TxQueryService.query(db, journalId: journalId);
    expect(all.length, 405);
  });

  test('loadInitial：当月已含在最近 N 条内时正确去重', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    // limit 很大时：最近 = 全部 405；当月 5 条与最近重叠 → 去重后仍是 405
    await c.loadInitial(limit: 1000, now: DateTime(2026, 10, 15));
    expect(container.read(transactionsControllerProvider).length, 405);
  });

  test('TxQueryService.byMonth：只返回该月、倒序、limit 生效', () async {
    final rows = await TxQueryService.byMonth(
      db,
      journalId: journalId,
      month: DateTime(2026, 10),
    );
    expect(rows.length, 5);
    expect(rows.first.amount, 1004, reason: '10/5 最新');
    final limited = await TxQueryService.byMonth(
      db,
      journalId: journalId,
      month: DateTime(2026, 10),
      limit: 2,
    );
    expect(limited.length, 2);
  });

  test('fullHistoryTransactionsProvider：需要全历史的页面仍拿到 405 条', () async {
    final rows =
        await container.read(fullHistoryTransactionsProvider(journalId).future);
    expect(rows.length, 405);
    // autoDispose：容器销毁后不残留
    expect(rows.whereType<TransactionBrief>().length, 405);
  });

  test('最近一条时间（用于自动跳月）不依赖内存 state', () async {
    final latest =
        await TxQueryService.latestDatetime(db, journalId: journalId);
    expect(latest, isNotNull);
    expect(latest!.year, 2026);
    expect(latest.month, 10);
    expect(latest.day, 5);
  });
}
