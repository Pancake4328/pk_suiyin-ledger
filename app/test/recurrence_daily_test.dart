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

  group('Recurrence 模型（daily/auto）', () {
    test('daily day 固定为 0 且 auto 往返保留', () {
      const rec = Recurrence(freq: 'daily', day: 0, auto: true);
      final parsed = Recurrence.fromJson(jsonEncode(rec.toJson()));
      expect(parsed, isNotNull);
      expect(parsed!.freq, 'daily');
      expect(parsed.day, 0);
      expect(parsed.auto, isTrue);
    });

    test('daily day != 0 → null；缺 auto 字段视为 false', () {
      expect(
        Recurrence.fromJson(jsonEncode({'freq': 'daily', 'day': 1})),
        isNull,
      );
      final parsed = Recurrence.fromJson(
        jsonEncode({'freq': 'daily', 'day': 0, 'enabled': true}),
      );
      expect(parsed, isNotNull);
      expect(parsed!.auto, isFalse, reason: '旧数据缺 auto 一律关闭');
    });
  });

  group('nextDate daily', () {
    test('跨天且保留时分秒毫秒', () {
      const rec = Recurrence(freq: 'daily', day: 0);
      expect(
        RecurrenceService.nextDate(
          rec,
          DateTime(2026, 8, 15, 12, 30, 45, 123),
        ),
        DateTime(2026, 8, 16, 12, 30, 45, 123),
      );
    });

    test('跨月：1/31 → 2/1', () {
      const rec = Recurrence(freq: 'daily', day: 0);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 1, 31, 8)),
        DateTime(2026, 2, 1, 8),
      );
    });

    test('跨年：12/31 → 次年 1/1', () {
      const rec = Recurrence(freq: 'daily', day: 0);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 12, 31, 8)),
        DateTime(2027, 1, 1, 8),
      );
    });
  });

  group('nextDate 月末回归', () {
    test('monthly 31 日：平年 1/31 → 2/28', () {
      const rec = Recurrence(freq: 'monthly', day: 31);
      expect(
        RecurrenceService.nextDate(rec, DateTime(2026, 1, 31)),
        DateTime(2026, 2, 28),
      );
    });
  });

  group('generateDueOnLaunch', () {
    test('daily 连续补齐 3 期（3 天前 + auto=true）', () async {
      final today = DateTime(2026, 3, 10, 8);
      await insertTx(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

      final created = await service.generateDueOnLaunch(now: today);

      expect(created, 3);
      final all = await db.select(db.transactions).get();
      expect(all, hasLength(4));
      final dates = all.map((t) => t.datetime).toList()..sort();
      expect(dates, [
        DateTime(2026, 3, 7, 8),
        DateTime(2026, 3, 8, 8),
        DateTime(2026, 3, 9, 8),
        DateTime(2026, 3, 10, 8),
      ]);
    });

    test('幂等：再次调用返回 0 且总条数不变', () async {
      final today = DateTime(2026, 3, 10, 8);
      await insertTx(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

      expect(await service.generateDueOnLaunch(now: today), 3);
      final before = await db.select(db.transactions).get();
      expect(await service.generateDueOnLaunch(now: today), 0);
      final after = await db.select(db.transactions).get();
      expect(after.length, before.length);
    });

    test('auto=false：不生成', () async {
      final today = DateTime(2026, 3, 10, 8);
      await insertTx(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: false),
      );

      expect(await service.generateDueOnLaunch(now: today), 0);
      expect(await db.select(db.transactions).get(), hasLength(1));
    });

    test('未到期（下一次在今天之后）：不生成', () async {
      final today = DateTime(2026, 3, 10, 8);
      await insertTx(
        datetime: DateTime(2026, 3, 10, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

      expect(await service.generateDueOnLaunch(now: today), 0);
      expect(await db.select(db.transactions).get(), hasLength(1));
    });
  });
}
