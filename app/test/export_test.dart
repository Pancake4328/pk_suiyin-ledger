import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_controller.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/import_export/export_service.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transfer_service.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late AccountsController accounts;
  late CategoriesController categories;
  late TagsController tags;
  late TransactionsController transactions;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.attachments).go();
    await db.delete(db.transactions).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    tags = container.read(tagsControllerProvider.notifier);
    transactions = container.read(transactionsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('export-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  group('导出功能（M3.2）', () {
    test('exportCsv：BOM/列头/支出收入转账行/中文正常', () async {
      await register();

      final cash = await accounts.create(
        journalId: journalId,
        name: '现金',
        type: 'cash',
        initialBalance: 100000000,
        icon: '💵',
      );
      await accounts.create(
        journalId: journalId,
        name: '第二账户',
        type: 'cash',
      );

      final food = await categories.create(
        journalId: journalId,
        name: '餐饮',
        icon: '🍜',
        type: 'expense',
      );

      final trip = await tags.create('出差', color: 'blue');

      await transactions.add(
        journalId: journalId,
        accountId: cash.id,
        type: 'expense',
        amount: 15000,
        categoryId: food.id,
        datetime: DateTime(2026, 8, 15, 12, 30),
        note: '中午吃饭',
        tagIds: [trip.id],
      );
      await transactions.add(
        journalId: journalId,
        accountId: cash.id,
        type: 'income',
        amount: 80000,
        datetime: DateTime(2026, 8, 16, 10),
        note: '工资',
      );

      final second = await (db.select(db.accounts)
            ..where((t) => t.name.equals('第二账户')))
          .getSingle();
      final transfer = TransferService(db);
      await transfer.transfer(
        fromAccountId: cash.id,
        toAccountId: second.id,
        amount: 5000,
        datetime: DateTime(2026, 8, 17, 9),
        note: '转账',
      );

      final service = ExportService(db);
      final csv = await service.exportCsv(journalId: journalId);

      expect(csv, startsWith('\uFEFF'));
      expect(csv, contains('账本,账户,类型,分类,标签,金额(元),日期,备注,附件'));

      expect(csv, contains('支出,餐饮,出差,150.00,2026-08-15 12:30,中午吃饭'));
      expect(csv, contains('中午吃饭'));

      expect(csv, contains('收入'));
      expect(csv, contains('800.00'));
      expect(csv, contains('工资'));

      final transferLines =
          csv.split('\n').where((l) => l.contains(',转账,')).length;
      expect(transferLines, 2);
    });

    test('exportJson：version/exportedAt/transactions=4/attachments 数组/expense 字段', () async {
      await register();

      final cash = await accounts.create(
        journalId: journalId,
        name: '现金',
        type: 'cash',
        initialBalance: 100000000,
        icon: '💵',
      );
      await accounts.create(
        journalId: journalId,
        name: '第二账户',
        type: 'cash',
      );

      final food = await categories.create(
        journalId: journalId,
        name: '餐饮',
        icon: '🍜',
        type: 'expense',
      );

      await transactions.add(
        journalId: journalId,
        accountId: cash.id,
        type: 'expense',
        amount: 15000,
        categoryId: food.id,
        datetime: DateTime(2026, 8, 15, 12, 30),
        note: '中午吃饭',
      );
      await transactions.add(
        journalId: journalId,
        accountId: cash.id,
        type: 'income',
        amount: 80000,
        datetime: DateTime(2026, 8, 16, 10),
        note: '工资',
      );

      final second = await (db.select(db.accounts)
            ..where((t) => t.name.equals('第二账户')))
          .getSingle();
      final transfer = TransferService(db);
      await transfer.transfer(
        fromAccountId: cash.id,
        toAccountId: second.id,
        amount: 5000,
        datetime: DateTime(2026, 8, 17, 9),
        note: '转账',
      );

      final service = ExportService(db);
      final json = await service.exportJson(journalId: journalId);

      final map = jsonDecode(json) as Map<String, dynamic>;
      expect(map['version'], 1);
      final exportedAt = map['exportedAt'] as String;
      expect(exportedAt, isNotEmpty);

      final data = map['data'] as Map<String, dynamic>;
      final txList = (data['transactions'] as List).cast<Map<String, dynamic>>();
      expect(txList, hasLength(4));
      expect(data['attachments'], isA<List<dynamic>>());

      final expense = txList.singleWhere((t) => t['type'] == 'expense');
      expect(expense['amount'], 15000);
      expect(expense['categoryId'], food.id);
    });
  });
}