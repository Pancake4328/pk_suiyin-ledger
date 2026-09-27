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
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_detail_screen.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 三十三期 F2：详情页「生成下一笔」按钮的可见提示（UI 层）。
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
        .register('p33-f2-ui', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = (await container
            .read(accountsControllerProvider.notifier)
            .create(
              journalId: journalId,
              name: '现金',
              type: 'cash',
              initialBalance: 100000000,
            ))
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

  Future<Transaction> insertTx(DateTime datetime, Recurrence rec) async {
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

  Widget screen(TransactionBrief brief) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: TxDetailScreen(brief: brief)),
      );

  testWidgets('下一期在未来：点按钮提示「尚未到期，暂不生成」且不落库', (tester) async {
    final today = DateTime.now();
    final tx = await insertTx(
      DateTime(today.year, today.month, today.day, 9),
      const Recurrence(freq: 'daily', day: 0),
    );

    await tester.pumpWidget(screen(TransactionBrief.fromTransaction(tx)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('生成下一笔'));
    await tester.pumpAndSettle();

    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    expect(
      find.text('下一期为 ${_ymd(tomorrow)}，尚未到期，暂不生成'),
      findsOneWidget,
    );
    expect(await db.select(db.transactions).get(), hasLength(1),
        reason: '未来账单不得落库');
  });

  testWidgets('到期当天：点按钮照常生成并提示已生成', (tester) async {
    final today = DateTime.now();
    final tx = await insertTx(
      DateTime(today.year, today.month, today.day - 1, 9),
      const Recurrence(freq: 'daily', day: 0),
    );

    await tester.pumpWidget(screen(TransactionBrief.fromTransaction(tx)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('生成下一笔'));
    await tester.pumpAndSettle();

    expect(find.text('已生成下一笔'), findsOneWidget);
    expect(await db.select(db.transactions).get(), hasLength(2));
  });
}
