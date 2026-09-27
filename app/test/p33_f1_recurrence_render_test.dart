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
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十三期 F1 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p33_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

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
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int foodId;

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
        .register('p33-render', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = (await container
            .read(accountsControllerProvider.notifier)
            .create(journalId: journalId, name: '招商银行', type: 'savings'))
        .id;
    foodId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(
              journalId: journalId,
              name: '房租',
              type: 'expense',
              icon: 'material:home',
            ))
        .id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Transaction> insertTx({
    required DateTime datetime,
    int amount = 180000,
    Recurrence? rec,
  }) async {
    final now = DateTime.now();
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: amount,
            categoryId: Value(foodId),
            datetime: datetime,
            note: const Value('每月房租'),
            recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: Theme(data: _cjkTheme(AppTheme.light(Colors.teal)), child: child),
      );

  testWidgets('周期管理卡片（只统计）出图', (tester) async {
    final a = await insertTx(
      datetime: DateTime(2026, 3, 1, 8),
      rec: const Recurrence(freq: 'monthly', day: 1, auto: true),
    );
    await insertTx(
      datetime: DateTime(2026, 4, 1, 8),
      rec: Recurrence(freq: 'monthly', day: 1, sid: a.id),
    );
    await insertTx(
      datetime: DateTime(2026, 5, 1, 8),
      rec: Recurrence(freq: 'monthly', day: 1, sid: a.id),
    );
    await insertTx(
      datetime: DateTime(2026, 2, 20, 9),
      amount: 9900,
      rec: const Recurrence(freq: 'weekly', day: 5, auto: false, enabled: false),
    );

    final file = await renderToPng(
      tester,
      wrap(const RecurrenceManagementScreen()),
      '$_outDir/p33_f1_management.png',
      size: const Size(420, 900),
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('周期二级页（按需分页 + 统计）出图', (tester) async {
    final a = await insertTx(
      datetime: DateTime(2026, 3, 1, 8),
      rec: const Recurrence(freq: 'monthly', day: 1, auto: true),
    );
    for (var i = 1; i <= 4; i++) {
      await insertTx(
        datetime: DateTime(2026, 3, 1, 8).add(Duration(days: 30 * i)),
        rec: Recurrence(freq: 'monthly', day: 1, sid: a.id),
      );
    }
    final view = (await RecurrenceService(db).listRules()).single;

    final file = await renderToPng(
      tester,
      wrap(RecurrenceGeneratedScreen(view: view)),
      '$_outDir/p33_f1_generated.png',
      size: const Size(420, 640),
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  });
}
