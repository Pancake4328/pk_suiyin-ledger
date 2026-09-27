import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十三期 F2：生成下一笔不得产生未来账单。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late int journalId;
  late int accountId;
  late int categoryId;
  late RecurrenceService service;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: 1,
          name: '测试账本',
          createdAt: DateTime.now(),
        ));
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
        ));
    categoryId = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId,
          name: '房租',
          type: 'expense',
        ));
    service = RecurrenceService(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<Transaction> insertTx({
    required DateTime datetime,
    required Recurrence rec,
  }) async {
    final now = DateTime.now();
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 2000,
            categoryId: Value(categoryId),
            datetime: datetime,
            note: const Value('伙食'),
            recurrence: Value(jsonEncode(rec.toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<List<Transaction>> allTx() => db.select(db.transactions).get();

  group('三十三期 F2 generateNext：不得生成未来账单', () {
    test('下一期在未来 → 不生成、抛明确提示、库中无未来流水', () async {
      // 今天 = 2026-10-01；daily 源流水 2026-10-01 09:00 → 下一期 10-02。
      final tx = await insertTx(
        datetime: DateTime(2026, 10, 1, 9),
        rec: const Recurrence(freq: 'daily', day: 0),
      );
      final now = DateTime(2026, 10, 1, 10);

      await expectLater(
        service.generateNext(tx.id, now: now),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            '下一期为 2026-10-02，尚未到期，暂不生成',
          ),
        ),
      );

      expect(await allTx(), hasLength(1), reason: '未来期次不得落库');
      final rows = await allTx();
      expect(
        rows.any((t) => Recurrence.fromJson(t.recurrence)?.sid == tx.id),
        isFalse,
        reason: '不得出现该规则生成记录',
      );
    });

    test('到期当天（下一期 = 今天 23:59:59 边界）→ 照常生成', () async {
      // daily：9/30 23:59:59 → 下一期 10/01 23:59:59（恰为今天最后一秒）。
      final tx = await insertTx(
        datetime: DateTime(2026, 9, 30, 23, 59, 59),
        rec: const Recurrence(freq: 'daily', day: 0),
      );
      final now = DateTime(2026, 10, 1, 10);

      final next = await service.generateNext(tx.id, now: now);

      expect(next.datetime, DateTime(2026, 10, 1, 23, 59, 59));
      expect(await allTx(), hasLength(2));
    });

    test('月周期到期当天 → 生成；更晚一期（未来）→ 不生成', () async {
      final due = await insertTx(
        datetime: DateTime(2026, 9, 15, 8),
        rec: const Recurrence(freq: 'monthly', day: 1),
      );
      // 10/01 当天：下一期为 10-01 08:00 ≤ 今天 23:59:59 → 生成。
      final next =
          await service.generateNext(due.id, now: DateTime(2026, 10, 1, 10));
      expect(next.datetime, DateTime(2026, 10, 1, 8));

      final future = await insertTx(
        datetime: DateTime(2026, 10, 15, 8),
        rec: const Recurrence(freq: 'monthly', day: 1),
      );
      // 10/15 的下一期为 11-01 → 未来，不生成。
      await expectLater(
        service.generateNext(future.id, now: DateTime(2026, 10, 1, 10)),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('尚未到期'))),
      );
      final created = (await allTx())
          .where((t) => Recurrence.fromJson(t.recurrence)?.sid == future.id)
          .toList();
      expect(created, isEmpty, reason: '不得产生未来账单');
    });

    test('单条与批量/自动口径一致：未来期次任何入口都不生成', () async {
      final tx = await insertTx(
        datetime: DateTime(2026, 10, 1, 9),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      final now = DateTime(2026, 10, 1, 10);

      // 单条入口。
      await expectLater(
        service.generateNext(tx.id, now: now),
        throwsA(isA<StateError>()),
      );
      // 批量单规则入口。
      final outcome = await service.generateForRule(tx.id, now: now);
      expect(outcome.generated, 0);
      expect(outcome.isUpToDate, isTrue);
      // 全部规则入口。
      expect((await service.generateAllDue(now: now)).created, 0);
      // 冷启动自动补齐入口。
      expect(await service.generateDueOnLaunch(now: now), 0);

      expect(await allTx(), hasLength(1), reason: '任何入口都不得生成未来账单');
    });

    test('到期时单条生成后，批量入口不再越过今天继续生成', () async {
      final tx = await insertTx(
        datetime: DateTime(2026, 9, 30, 9),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      final now = DateTime(2026, 10, 1, 10);

      final next = await service.generateNext(tx.id, now: now);
      expect(next.datetime, DateTime(2026, 10, 1, 9));

      // 游标已是 10-01，下一期 10-02 属未来 → 批量不再生成。
      final outcome = await service.generateForRule(tx.id, now: now);
      expect(outcome.generated, 0);
      final rows = await allTx();
      expect(rows, hasLength(2));
      expect(
        rows.every((t) => !t.datetime.isAfter(DateTime(2026, 10, 1, 23, 59, 59))),
        isTrue,
        reason: '库中不得出现晚于今天的流水',
      );
    });
  });
}
