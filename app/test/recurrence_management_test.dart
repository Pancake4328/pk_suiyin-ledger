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

  Future<Transaction> insertRule({DateTime? from}) => insertTx(
        datetime: from ?? DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

  group('周期管理（sid 归属）', () {
    test('listRules 只返回源规则：生成 3 条后仍为 1 条规则', () async {
      final source = await insertRule();

      final created =
          await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8));
      expect(created, 3);

      final rules = await service.listRules();
      expect(rules, hasLength(1), reason: '生成记录不应被当成新规则');
      expect(rules.first.source.id, source.id);
      expect(rules.first.generatedCount, 3);
    });

    test('listGenerated 返回 3 条且日期倒序', () async {
      final source = await insertRule();
      await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8));

      final generated = await service.listGenerated(source.id);
      expect(generated, hasLength(3));
      expect(
        generated.map((t) => t.datetime).toList(),
        [
          DateTime(2026, 3, 10, 8),
          DateTime(2026, 3, 9, 8),
          DateTime(2026, 3, 8, 8),
        ],
      );
    });

    test('setEnabled(false) 后 generateDueOnLaunch 不再生成', () async {
      final source = await insertRule();
      // 先补一期，确认规则本来会生成
      expect(
        await service.generateDueOnLaunch(now: DateTime(2026, 3, 8, 8)),
        1,
      );

      await service.setEnabled(source.id, false);
      final before = await db.select(db.transactions).get();

      expect(
        await service.generateDueOnLaunch(now: DateTime(2026, 3, 12, 8)),
        0,
      );
      final after = await db.select(db.transactions).get();
      expect(after.length, before.length);

      final rules = await service.listRules();
      expect(rules.first.rule.enabled, isFalse);
      expect(rules.first.nextDate, isNull);
    });

    test('deleteGenerated 删除 1 条后剩 2 条且账户余额重算正确', () async {
      final source = await insertRule();
      await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8));

      final generated = await service.listGenerated(source.id);
      expect(generated, hasLength(3));

      await service.deleteGenerated(generated.first.id);

      expect(await service.listGenerated(source.id), hasLength(2));
      final account = await (db.select(db.accounts)
            ..where((t) => t.id.equals(accountId)))
          .getSingle();
      // 源流水 + 2 条生成记录，共 3 笔支出 × 2000 分
      expect(account.balance, -6000);
    });

    test('setRecurrence(null) 删除规则但保留流水', () async {
      final source = await insertRule();
      expect(await service.listRules(), hasLength(1));

      await service.setRecurrence(source.id, null);

      expect(await service.listRules(), isEmpty);
      final row = await (db.select(db.transactions)
            ..where((t) => t.id.equals(source.id)))
          .getSingleOrNull();
      expect(row, isNotNull, reason: '删除规则仅取消 recurrence，流水保留');
      expect(row!.recurrence, isNull);
    });

    test('生成记录的 recurrence.sid 指向源规则 id，源规则自身为 null', () async {
      final source = await insertRule();
      await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8));

      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(4));
      for (final row in rows) {
        final rec = Recurrence.fromJson(row.recurrence);
        expect(rec, isNotNull);
        if (row.id == source.id) {
          expect(rec!.sid, isNull);
        } else {
          expect(rec!.sid, source.id);
        }
      }
    });
  });
}
