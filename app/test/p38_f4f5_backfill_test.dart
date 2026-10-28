import 'dart:io';

import 'package:drift/drift.dart' show Value;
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

/// 三十八期 F4/F5：补齐进度、取消、单次上限、失败原因可见。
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
    SharedPreferences.setMockInitialValues({'recurrence_last_error': '上次失败原因'});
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

  Future<int> seedDailyRule(DateTime start) => db
      .into(db.transactions)
      .insert(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 1000,
        categoryId: Value(catId),
        datetime: start,
        createdAt: start,
        updatedAt: start,
        recurrence: const Value(
            '{"freq":"daily","day":0,"enabled":true,"auto":true}'),
      ));

  test('补齐上报进度（回调收到递增条数）', () async {
    final id = await seedDailyRule(DateTime(2025, 1, 1, 8));
    final progress = <int>[];
    final outcome = await service.generateForRule(
      id,
      onProgress: progress.add,
    );
    expect(outcome.generated, greaterThan(300));
    expect(progress, isNotEmpty, reason: '应上报进度');
    expect(progress.last, outcome.generated, reason: '最后一次进度 == 总数');
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThan(progress[i - 1]));
    }
  });

  test('取消：已生成的保留，再次补齐可继续（幂等可续）', () async {
    final id = await seedDailyRule(DateTime(2024, 1, 1, 8));
    final first = await service.generateForRule(
      id,
      shouldCancel: () => true, // 第一批后即取消
    );
    expect(first.generated, lessThan(300), reason: '取消后只生成少量');
    expect(first.generated, greaterThan(0));

    final second = await service.generateForRule(id);
    final all = await db.select(db.transactions).get();
    expect(second.generated, greaterThan(0), reason: '可继续补齐剩余期次');
    expect(all.length, 1 + first.generated + second.generated);
    expect(await verifyRunningBalances(db), isEmpty);
  });

  test('单次上限 5000 期：到上限提前结束并保留可续', () async {
    final id = await seedDailyRule(DateTime(2021, 1, 2, 8));
    // 5 年按日 ≈ 1800 期 < 5000，用更小上限验证截断语义
    final capped = await service.generateForRule(id, maxCount: 120);
    expect(capped.generated, 120, reason: '到上限即停');
    final rest = await service.generateForRule(id, maxCount: 5000);
    expect(rest.generated, greaterThan(1000), reason: '剩余可继续补齐');
  });

  test('失败原因可见：record/read 往返 + 成功后清除', () async {
    expect(await RecurrenceService.readLastError(), '上次失败原因');
    await RecurrenceService.recordLastError('数据库忙');
    expect(await RecurrenceService.readLastError(), '数据库忙');
    await RecurrenceService.recordLastError(null);
    expect(await RecurrenceService.readLastError(), isNull);
  });
}
