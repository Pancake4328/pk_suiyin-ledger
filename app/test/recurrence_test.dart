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
          icon: const Value('📒'),
          createdAt: DateTime.now(),
        ));
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          icon: const Value('💳'),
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

  String enc(Map<String, dynamic> map) => jsonEncode(map);

  group('Recurrence 模型', () {
    test('toJson/fromJson 往返（monthly/weekly/yearly）', () {
      const cases = [
        Recurrence(freq: 'monthly', day: 15),
        Recurrence(freq: 'weekly', day: 1, enabled: false),
        Recurrence(freq: 'yearly', day: 815),
      ];
      for (final rec in cases) {
        final parsed = Recurrence.fromJson(jsonEncode(rec.toJson()));
        expect(parsed, isNotNull);
        expect(parsed!.freq, rec.freq);
        expect(parsed.day, rec.day);
        expect(parsed.enabled, rec.enabled);
      }
    });

    test('非法 JSON / 非法 freq / 缺字段 → null，enabled 缺省为 true', () {
      expect(Recurrence.fromJson('not-a-json'), isNull);
      expect(Recurrence.fromJson(''), isNull);
      expect(Recurrence.fromJson(enc({'freq': 'daily', 'day': 1})), isNull,
          reason: 'daily 不提供');
      expect(Recurrence.fromJson(enc({'freq': 'monthly'})), isNull,
          reason: '缺 day');
      expect(Recurrence.fromJson('{}'), isNull);
      final parsed = Recurrence.fromJson(enc({'freq': 'weekly', 'day': 3}));
      expect(parsed, isNotNull);
      expect(parsed!.enabled, isTrue);
    });
  });

  group('nextDate', () {
    test('monthly 15 日：时间保留 + 当日触发走下月', () {
      const rec = Recurrence(freq: 'monthly', day: 15);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 8, 15, 12, 30)),
        DateTime(2026, 9, 15, 12, 30),
      );
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 8, 20)),
        DateTime(2026, 9, 15),
      );
    });

    test('月尾处理：31 日在 9 月退化为 9-30，12 月→次年 1 月 31', () {
      const rec = Recurrence(freq: 'monthly', day: 31);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 8, 31)),
        DateTime(2026, 9, 30),
      );
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 12, 31)),
        DateTime(2027, 1, 31),
      );
    });

    test('weekly：周一（day=1）从周一/周二出发都落到下一周一', () {
      const rec = Recurrence(freq: 'weekly', day: 1);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 8, 17)), // 周一
        DateTime(2026, 8, 24),
      );
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 8, 18)), // 周二
        DateTime(2026, 8, 24),
      );
    });

    test('yearly 229：闰 2-29 → 平年 2-28 → 次年仍 2-28', () {
      const rec = Recurrence(freq: 'yearly', day: 229);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2024, 2, 29)),
        DateTime(2025, 2, 28),
      );
      expect(
        RecurrenceService.nextDate(rec, DateTime(2025, 2, 28)),
        DateTime(2026, 2, 28),
      );
    });
  });

  group('setRecurrence / generateNext', () {
    Future<Transaction> insertTx({
      required DateTime datetime,
      Recurrence? rec,
      String note = '伙食',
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
              note: Value(note),
              recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      return (await (db.select(db.transactions)..where((t) => t.id.equals(id)))
          .getSingle());
    }

    test('setRecurrence 写入/取消：JSON 落库后 generateNext 可读', () async {
      final tx = await insertTx(datetime: DateTime(2026, 8, 5));
      const rec = Recurrence(freq: 'monthly', day: 15);
      await service.setRecurrence(tx.id, rec);
      var row = await (db.select(db.transactions)
            ..where((t) => t.id.equals(tx.id)))
          .getSingle();
      final parsed = Recurrence.fromJson(row.recurrence);
      expect(parsed, isNotNull);
      expect(parsed!.day, 15);

      await service.setRecurrence(tx.id, null);
      row = await (db.select(db.transactions)
            ..where((t) => t.id.equals(tx.id)))
          .getSingle();
      expect(row.recurrence, isNull);
    });

    test('generateNext：复制流水并生成下一笔（金额/账户/分类/note 相同）', () async {
      const rec = Recurrence(freq: 'monthly', day: 15);
      final tx = await insertTx(
        datetime: DateTime(2026, 8, 15, 12, 30),
        rec: rec,
        note: '房租',
      );

      final next = await service.generateNext(
        tx.id,
        now: DateTime(2026, 9, 15, 23, 59, 59),
      );

      expect(next.id, isNot(tx.id));
      expect(next.journalId, tx.journalId);
      expect(next.accountId, tx.accountId);
      expect(next.type, tx.type);
      expect(next.amount, tx.amount);
      expect(next.categoryId, tx.categoryId);
      expect(next.note, '房租');
      expect(next.datetime, DateTime(2026, 9, 15, 12, 30), reason: '下月 15 日');
      final nextRec = Recurrence.fromJson(next.recurrence);
      expect(nextRec, isNotNull);
      expect(nextRec!.freq, 'monthly');
      expect(nextRec.day, 15);
      expect(next.version, 1);

      final all = await db.select(db.transactions).get();
      expect(all, hasLength(2));
    });

    test('未设重复规则（setRecurrence(null)）→ generateNext 抛 StateError', () async {
      final tx = await insertTx(datetime: DateTime(2026, 8, 15));
      await service.setRecurrence(tx.id, null);

      await expectLater(
        service.generateNext(tx.id),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '该流水未设重复'),
        ),
      );
      expect(await db.select(db.transactions).get(), hasLength(1));
    });
  });
}