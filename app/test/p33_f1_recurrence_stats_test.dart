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

/// 三十三期 F1：周期管理「只统计、明细按需分页」服务层验证。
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
    required int amount,
    Recurrence? rec,
  }) async {
    final now = DateTime.now();
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: amount,
            categoryId: Value(categoryId),
            datetime: datetime,
            note: const Value('伙食'),
            recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<Transaction> insertRule(DateTime from,
          {int amount = 2000, bool auto = true}) =>
      insertTx(
        datetime: from,
        amount: amount,
        rec: Recurrence(freq: 'daily', day: 0, auto: auto),
      );

  Future<void> insertGenerated(int sid, DateTime datetime, int amount) =>
      insertTx(
        datetime: datetime,
        amount: amount,
        rec: Recurrence(freq: 'daily', day: 0, sid: sid),
      );

  group('三十三期 F1 listRules 聚合统计（不读明细）', () {
    test('条数与合计金额按规则聚合，源流水不计入', () async {
      final a = await insertRule(DateTime(2026, 3, 1, 8), amount: 2000);
      final b = await insertRule(DateTime(2026, 3, 1, 9), amount: 500);
      await insertGenerated(a.id, DateTime(2026, 3, 2, 8), 2000);
      await insertGenerated(a.id, DateTime(2026, 3, 3, 8), 2500);
      await insertGenerated(a.id, DateTime(2026, 3, 4, 8), 3000);
      await insertGenerated(b.id, DateTime(2026, 3, 2, 9), 500);
      await insertGenerated(b.id, DateTime(2026, 3, 3, 9), 700);

      final rules = await service.listRules();
      expect(rules, hasLength(2));

      final ra = rules.firstWhere((r) => r.source.id == a.id);
      expect(ra.generatedCount, 3, reason: '只统计生成记录，源流水不计入');
      expect(ra.generatedTotal, 7500, reason: '2000+2500+3000');

      final rb = rules.firstWhere((r) => r.source.id == b.id);
      expect(rb.generatedCount, 2);
      expect(rb.generatedTotal, 1200);

      // 与明细查询口径一致（小数据量对照）。
      final detailA = await service.listGenerated(a.id);
      expect(detailA, hasLength(ra.generatedCount));
      expect(detailA.fold<int>(0, (s, t) => s + t.amount), ra.generatedTotal);
    });

    test('nextDate 以最新生成记录为游标', () async {
      final a = await insertRule(DateTime(2026, 3, 1, 8));
      await insertGenerated(a.id, DateTime(2026, 3, 5, 8), 2000);

      final rules = await service.listRules();
      final ra = rules.single;
      // daily：2026-03-05 的下一期 = 2026-03-06 08:00
      expect(ra.nextDate, DateTime(2026, 3, 6, 8));
    });
  });

  group('三十三期 F1 listGeneratedPage 按规则分页', () {
    test('只返回该规则，且按日期倒序、LIMIT/OFFSET 分页', () async {
      final a = await insertRule(DateTime(2026, 3, 1, 8));
      final b = await insertRule(DateTime(2026, 3, 1, 9));
      for (var i = 1; i <= 5; i++) {
        await insertGenerated(a.id, DateTime(2026, 3, i + 1, 8), 2000 + i);
      }
      for (var i = 1; i <= 3; i++) {
        await insertGenerated(b.id, DateTime(2026, 3, i + 1, 9), 500 + i);
      }

      final page1 = await service.listGeneratedPage(a.id, limit: 2, offset: 0);
      expect(page1, hasLength(2));
      expect(page1.map((t) => t.datetime).toList(), [
        DateTime(2026, 3, 6, 8),
        DateTime(2026, 3, 5, 8),
      ]);
      for (final t in page1) {
        expect(Recurrence.fromJson(t.recurrence)!.sid, a.id,
            reason: '不得混入其它规则');
      }

      final page2 = await service.listGeneratedPage(a.id, limit: 2, offset: 2);
      expect(page2.map((t) => t.datetime).toList(), [
        DateTime(2026, 3, 4, 8),
        DateTime(2026, 3, 3, 8),
      ]);

      final page3 = await service.listGeneratedPage(a.id, limit: 2, offset: 4);
      expect(page3, hasLength(1));
      expect(page3.single.datetime, DateTime(2026, 3, 2, 8));

      final empty = await service.listGeneratedPage(a.id, limit: 2, offset: 5);
      expect(empty, isEmpty);
    });

    test('generatedStats 与分页明细一致', () async {
      final a = await insertRule(DateTime(2026, 3, 1, 8));
      for (var i = 1; i <= 4; i++) {
        await insertGenerated(a.id, DateTime(2026, 3, i + 1, 8), 100 * i);
      }
      final stats = await service.generatedStats(a.id);
      expect(stats.count, 4);
      expect(stats.total, 100 + 200 + 300 + 400);
    });
  });
}
