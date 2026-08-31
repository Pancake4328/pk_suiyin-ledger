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
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_providers.dart';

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
  late int journalId;
  late int accountId;
  late int categoryId;
  late int incomeCategoryId;
  late int tagId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    await auth.register('forms-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    await categories.ensureSeeded();
    final account = await accounts.create(
        journalId: journalId, name: '现金', type: 'cash');
    accountId = account.id;
    final category = await categories.create(
        journalId: journalId, name: '餐饮', type: 'expense');
    categoryId = category.id;
    final incomeCategory = await categories.create(
        journalId: journalId, name: '工资', type: 'income');
    incomeCategoryId = incomeCategory.id;
    final tag =
        await container.read(tagsControllerProvider.notifier).create('出差');
    tagId = tag.id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('表单增强（M4.2）', () {
    test('记账带标签：add 传 tagIds → TxTags 关联可查', () async {
      final tx = await container
          .read(transactionsControllerProvider.notifier)
          .add(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 1000,
            categoryId: categoryId,
            datetime: DateTime(2026, 8, 15, 12, 30),
            note: '带标签',
            tagIds: [tagId],
          );
      final refs = await (db.select(db.txTags)
            ..where((t) => t.txId.equals(tx.id)))
          .get();
      expect(refs.map((r) => r.tagId), contains(tagId));
    });

    test('日期预填：datetime 使用传入值而非 now', () async {
      final tx = await container
          .read(transactionsControllerProvider.notifier)
          .add(
            journalId: journalId,
            accountId: accountId,
            type: 'income',
            amount: 50000,
            categoryId: incomeCategoryId,
            datetime: DateTime(2025, 12, 31, 8, 0),
            note: '日期测试',
          );
      expect(tx.datetime.year, 2025);
      expect(tx.datetime.month, 12);
      expect(tx.datetime.day, 31);
      expect(tx.datetime.hour, 8);
    });
  });
}