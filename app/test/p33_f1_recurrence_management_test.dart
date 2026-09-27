import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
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
import 'package:suiyin_ledger/src/features/settings/recurrence_generated_screen.dart';
import 'package:suiyin_ledger/src/features/settings/recurrence_management_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十三期 F1：卡片按钮 → 二级页；二级页只加载该规则且分页懒加载。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p33-f1', 'pw');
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

  Future<Transaction> insertTx({
    required DateTime datetime,
    int amount = 2000,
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

  Future<Transaction> insertRule(DateTime from) => insertTx(
        datetime: from,
        rec: const Recurrence(freq: 'monthly', day: 1, auto: true),
      );

  Future<void> insertGenerated(int sid, DateTime datetime, int amount) =>
      insertTx(
        datetime: datetime,
        amount: amount,
        rec: Recurrence(freq: 'monthly', day: 1, sid: sid),
      );

  Future<void> pumpManagement(WidgetTester tester) async {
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
  }

  testWidgets('卡片按钮进入二级页，且二级页只显示该规则的记录', (tester) async {
    final a = await insertRule(DateTime(2026, 3, 1, 8));
    final b = await insertRule(DateTime(2026, 3, 1, 9));
    await insertGenerated(a.id, DateTime(2026, 4, 1, 8), 2000);
    await insertGenerated(a.id, DateTime(2026, 5, 1, 8), 2000);
    await insertGenerated(b.id, DateTime(2026, 4, 1, 9), 700);

    await pumpManagement(tester);
    expect(find.text('生成记录 2 条'), findsOneWidget);
    expect(find.text('生成记录 1 条'), findsOneWidget);

    await tester.tap(find.text('生成记录 2 条'));
    await tester.pumpAndSettle();

    expect(find.byType(RecurrenceGeneratedScreen), findsOneWidget);
    // 二级页只显示规则 A 的两条（B 只有 1 条，若混入会多出）。
    expect(find.byType(SoftListTile), findsNWidgets(2));
    expect(find.text('2026-04-01'), findsOneWidget);
    expect(find.text('2026-05-01'), findsOneWidget);
    expect(find.text('生成条数'), findsOneWidget);
    expect(find.text('合计金额'), findsOneWidget);
    expect(find.text('-¥40.00'), findsWidgets); // 2 × ¥20.00
  });

  testWidgets('二级页分页懒加载：首屏一页，滚动到底再取', (tester) async {
    final a = await insertRule(DateTime(2026, 3, 1, 8));
    for (var i = 1; i <= 60; i++) {
      await insertGenerated(a.id, DateTime(2026, 3, 1, 8).add(Duration(days: i)),
          2000);
    }

    await pumpManagement(tester);
    await tester.tap(find.text('生成记录 60 条'));
    await tester.pumpAndSettle();

    // 首屏只加载一页（50），未加载完。
    expect(find.byType(SoftListTile), findsNWidgets(50));
    expect(find.text('已加载全部'), findsNothing);

    // 滚动到底触发下一页。
    await tester.drag(find.byType(ListView), const Offset(0, -6000));
    await tester.pumpAndSettle();

    expect(find.byType(SoftListTile), findsNWidgets(60));
    expect(find.text('已加载全部'), findsOneWidget);
  });
}
