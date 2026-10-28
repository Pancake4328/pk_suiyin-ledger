import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十八期 F6：性能预算护栏。
///
/// 基准库：3 万条（4.5 年 × 每月约 550 条，对应"每月四五百条、四五年"真实规模）。
/// 阈值取宽松值，只拦"数量级回退"。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  const budgetBackfill5y = 5000; // 5 年按日补齐（~1825 期）
  const budgetRecalc30k = 1500; // 3 万行余额重算
  const budgetMonthQuery = 800; // 账单页按月查询
  const budgetSwitchMonth = 800; // 切月（含一次查询）
  const budgetConcurrent = 3000; // 生成进行中发起查询

  late AppDatabase db;
  late int journalId;
  late int accountId;
  late int catId;
  final measured = <String, int>{};

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    // 直接建 user/journal，避免控制器开销
    final uid = await db.into(db.users).insert(UsersCompanion.insert(
          username: 'bench',
          passwordEnc: 'x',
          createdAt: DateTime(2020),
        ));
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: uid,
          name: '基准账本',
          createdAt: DateTime(2020),
        ));
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(1000000000),
          balance: const Value(1000000000),
        ));
    catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));

    const total = 30000;
    const perMonth = 550;
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < total; i++) {
      final monthIndex = i ~/ perMonth;
      final year = 2022 + monthIndex ~/ 12;
      final month = 1 + monthIndex % 12;
      final day = 1 + (i % 27);
      final at = DateTime(year, month, day, 8 + (i % 12), i % 60);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 1000 + (i % 5000),
        categoryId: Value(catId),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
    expect((await db.select(db.transactions).get()).length, total);
  });

  tearDownAll(() async {
    await db.close();
  });

  int msOf(Stopwatch sw) => sw.elapsedMilliseconds;

  test('账单页按月查询（30,000 行库）在预算内', () async {
    final sw = Stopwatch()..start();
    final rows = await TxQueryService.byMonth(
      db,
      journalId: journalId,
      month: DateTime(2026, 1),
      limit: 100,
    );
    final ms = msOf(sw);
    measured['byMonth(100)'] = ms;
    expect(rows.length, 100);
    expect(ms, lessThan(budgetMonthQuery), reason: '按月查询 ${ms}ms 超预算');
  });

  test('切月（两次按月查询）在预算内', () async {
    final sw = Stopwatch()..start();
    await TxQueryService.byMonth(
        db, journalId: journalId, month: DateTime(2026, 1), limit: 100);
    await TxQueryService.byMonth(
        db, journalId: journalId, month: DateTime(2025, 12), limit: 100);
    final ms = msOf(sw);
    measured['切月两次查询'] = ms;
    expect(ms, lessThan(budgetSwitchMonth), reason: '切月 ${ms}ms 超预算');
  });

  test('3 万行余额全量重算 < 1.5s', () async {
    await (db.update(db.transactions))
        .write(const TransactionsCompanion(balanceAfter: Value(null)));
    final sw = Stopwatch()..start();
    await recalcAccountBalances(db, accountId);
    final ms = msOf(sw);
    measured['余额重算(3 万行)'] = ms;
    expect(ms, lessThan(budgetRecalc30k), reason: '重算 ${ms}ms 超预算');
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('5 年前按日规则一次补齐（~1825 期）< 5s + 幂等', () async {
    final start = DateTime(2021, 1, 2, 9);
    final ruleId = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 3000,
            categoryId: Value(catId),
            datetime: start,
            createdAt: start,
            updatedAt: start,
            recurrence: const Value(
                '{"freq":"daily","day":0,"enabled":true,"auto":true}'),
          ),
        );
    final service = RecurrenceService(db);
    final sw = Stopwatch()..start();
    final outcome = await service.generateForRule(ruleId);
    final ms = msOf(sw);
    measured['5年按日补齐(${outcome.generated}期)'] = ms;
    expect(outcome.generated, greaterThan(1800), reason: '应一次补齐全部期次');
    expect(ms, lessThan(budgetBackfill5y), reason: '补齐 ${ms}ms 超预算');
    // 幂等：再跑一次 0 新增
    final again = await service.generateForRule(ruleId);
    expect(again.generated, 0);
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('补齐进行中发起按月查询不被长时间阻塞', () async {
    final start = DateTime(2020, 1, 2, 9);
    final ruleId = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 500,
            categoryId: Value(catId),
            datetime: start,
            createdAt: start,
            updatedAt: start,
            recurrence: const Value(
                '{"freq":"daily","day":0,"enabled":true,"auto":true}'),
          ),
        );
    final service = RecurrenceService(db);
    final gen = service.generateForRule(ruleId);
    // 生成过程中穿插 5 次按月查询
    final sw = Stopwatch()..start();
    for (var i = 0; i < 5; i++) {
      await TxQueryService.byMonth(
        db,
        journalId: journalId,
        month: DateTime(2026, 1),
        limit: 100,
      );
    }
    final queryMs = msOf(sw);
    final outcome = await gen;
    measured['并发生成中 5 次查询'] = queryMs;
    measured['并发生成期数'] = outcome.generated;
    expect(queryMs, lessThan(budgetConcurrent),
        reason: '生成进行中查询总耗时 ${queryMs}ms 超预算');
    expect(outcome.generated, greaterThan(1500));
  });

  test('实测数据（回填文档用）', () {
    debugPrint('=== 三十八期 F6 性能实测（30,000 行基准库）===');
    for (final e in measured.entries) {
      debugPrint('  ${e.key}: ${e.value} ms');
    }
    expect(measured.length, greaterThanOrEqualTo(6));
  });
}
