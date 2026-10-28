import 'dart:io';

import 'package:drift/drift.dart' show Value, OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十八期 F2：五年前起算的周期规则能**一次补齐全部期次**（且余额口径正确）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catId;
  late RecurrenceService service;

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
          balance: const Value(1000000000),
        ));
    catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    service = RecurrenceService(db);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// 建一条"五年前开始"的源规则流水。
  Future<int> seedRule({
    required String freqEncoded,
    required DateTime start,
  }) async {
    return db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: 1200,
          categoryId: Value(catId),
          datetime: start,
          createdAt: start,
          updatedAt: start,
          recurrence: Value(freqEncoded),
        ));
  }

  test('5 年前按日规则：一次补齐 ~1825 期，且不再受"一两百条"限制', () async {
    final start = DateTime(2021, 10, 28, 12);
    final ruleId = await seedRule(
      freqEncoded: '{"freq":"daily","day":0,"enabled":true,"auto":true}',
      start: start,
    );
    final sw = Stopwatch()..start();
    final outcome = await service.generateForRule(ruleId);
    final ms = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('=== 三十八期 F2：5 年按日补齐 ${outcome.generated} 条 / ${ms}ms ===');

    final all = await db.select(db.transactions).get();
    final generated = all.where((t) => t.id != ruleId).length;
    expect(generated, outcome.generated, reason: '返回值与落库条数一致');
    expect(outcome.generated, greaterThan(1800),
        reason: '5 年按日应生成 1800+ 期，而不是一两百条');
    expect(ms, lessThan(5000), reason: '补齐 ${ms}ms 超出 5s');

    // 幂等：再跑一次不新增
    final again = await service.generateForRule(ruleId);
    expect(again.generated, 0, reason: '重复补齐必须幂等');
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('5 年前按周规则：一次补齐 ~260 期', () async {
    // 2021-10-28 是周四
    final ruleId = await seedRule(
      freqEncoded: '{"freq":"weekly","day":4,"enabled":true,"auto":true}',
      start: DateTime(2021, 10, 28, 9),
    );
    final outcome = await service.generateForRule(ruleId);
    expect(outcome.generated, greaterThan(240));
    expect(outcome.generated, lessThan(290));
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('增量重算锚点正确：补齐后账户余额 == 逐笔递推末值', () async {
    final ruleId = await seedRule(
      freqEncoded: '{"freq":"daily","day":0,"enabled":true,"auto":true}',
      start: DateTime(2023, 1, 1, 8),
    );
    await service.generateForRule(ruleId);
    final account = await (db.select(db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingle();
    final txs = await (db.select(db.transactions)
          ..where((t) => t.accountId.equals(accountId))
          ..orderBy([(t) => OrderingTerm.asc(t.datetime)]))
        .get();
    final expected = account.initialBalance -
        txs.fold<int>(0, (s, t) => s + t.amount);
    expect(account.balance, expected, reason: '账户余额与全部流水口径一致');
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('auto=off 的规则不会被自动补齐（口径不变）', () async {
    final ruleId = await seedRule(
      freqEncoded: '{"freq":"daily","day":0,"enabled":true,"auto":false}',
      start: DateTime(2024, 1, 1),
    );
    final due = await service.generateDueOnLaunch();
    expect(due, 0);
    final generated = await service.generateForRule(ruleId);
    expect(generated.generated, greaterThan(100),
        reason: '手动补齐允许补 auto=false 的规则（既有口径）');
  });
}
