import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/recurrence_management_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 统计进入页面时 SQLite 实际执行的 SELECT 语句与其返回行数。
class _SqlProbe extends QueryInterceptor {
  final List<String> statements = [];
  final List<int> rowCounts = [];
  int get totalRows => rowCounts.fold(0, (a, b) => a + b);

  void reset() {
    statements.clear();
    rowCounts.clear();
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    statements.add(statement);
    rowCounts.add(rows.length);
    return rows;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  group('三十三期 F1 源码锁：不读取全量明细', () {
    test('周期管理页进入只用聚合统计，不调用全量 listGenerated', () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/recurrence_management_screen.dart',
      ).readAsStringSync();
      expect(src.contains('listRules('), isTrue, reason: '规则/统计走聚合查询');
      expect(src.contains('listGenerated('), isFalse,
          reason: '不得再调用全量明细查询');
      expect(src.contains('db.select(db.transactions).get()'), isFalse,
          reason: '不得整表读取流水');
    });

    test('二级页只按规则分页查询，不调用全量 listGenerated', () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/recurrence_generated_screen.dart',
      ).readAsStringSync();
      expect(src.contains('listGeneratedPage('), isTrue);
      expect(src.contains('listGenerated('), isFalse);
    });
  });

  group('三十三期 F1 大数据量：进入页面不加载明细', () {
    late AppDatabase db;
    late _SqlProbe probe;
    late ProviderContainer container;
    late int journalId;
    late int accountId;
    late int categoryId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      probe = _SqlProbe();
      db = AppDatabase.forTestingWith(
        NativeDatabase.memory().interceptWith(probe),
      );
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p33-big', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      journalId = journals.currentJournalId!;
      accountId = (await container
              .read(accountsControllerProvider.notifier)
              .create(journalId: journalId, name: '现金', type: 'cash'))
          .id;
      categoryId = (await container
              .read(categoriesControllerProvider.notifier)
              .create(journalId: journalId, name: '房租', type: 'expense'))
          .id;
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> insertGenerated(int sid, DateTime datetime, int amount) async {
      final now = DateTime.now();
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: amount,
            categoryId: Value(categoryId),
            datetime: datetime,
            note: const Value('伙食'),
            recurrence: Value(jsonEncode(
                Recurrence(freq: 'daily', day: 0, sid: sid).toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ));
    }

    testWidgets('造 1000 条明细：进入页面只读聚合行、统计正确', (tester) async {
      final source = await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: accountId,
              type: 'expense',
              amount: 2000,
              categoryId: Value(categoryId),
              datetime: DateTime(2026, 3, 1, 8),
              note: const Value('伙食'),
              recurrence: Value(jsonEncode(
                  const Recurrence(freq: 'daily', day: 0).toJson())),
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              version: const Value(1),
            ),
          );
      // 1000 条生成记录（若进入页面全量读取，将返回 ≥1000 行）。
      await db.transaction(() async {
        for (var i = 1; i <= 1000; i++) {
          await insertGenerated(
              source, DateTime(2026, 3, 1, 8).add(Duration(days: i)), 2000);
        }
      });

      // 仅统计进入页面后的查询。
      probe.reset();
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: RecurrenceManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 证据：实际读入内存的行数远小于 1000（聚合查询只返回 1 行汇总）。
      expect(probe.totalRows, lessThan(50),
          reason: '进入页面不得把 1000 条明细读进内存；实际读取行数=${probe.totalRows}');
      // 不得出现整表扫描（无 WHERE/GROUP BY 的 SELECT * FROM transactions）。
      expect(
        probe.statements
            .where((s) => s.trim() == 'SELECT * FROM "transactions"'),
        isEmpty,
        reason: '不得整表读取流水明细',
      );
      // 统计正确：卡片显示 1000 条。
      expect(find.text('生成记录 1000 条'), findsOneWidget);
    });

    test('服务层 listRules 在 2000 条明细下仍只返回聚合统计', () async {
      final service = RecurrenceService(db);
      final source = await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: accountId,
              type: 'expense',
              amount: 1500,
              categoryId: Value(categoryId),
              datetime: DateTime(2026, 1, 1, 8),
              note: const Value('伙食'),
              recurrence: Value(jsonEncode(
                  const Recurrence(freq: 'daily', day: 0).toJson())),
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              version: const Value(1),
            ),
          );
      await db.transaction(() async {
        for (var i = 1; i <= 2000; i++) {
          await insertGenerated(
              source, DateTime(2026, 1, 1, 8).add(Duration(days: i)), 1500);
        }
      });

      final rules = await service.listRules(journalId: journalId);
      expect(rules, hasLength(1));
      expect(rules.single.generatedCount, 2000);
      expect(rules.single.generatedTotal, 2000 * 1500);
    });
  });
}
