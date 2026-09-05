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
  late TransactionsController tx;
  late CategoriesController categories;
  late int journalId;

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
    tx = container.read(transactionsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    await auth.register('mgmt-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    await categories.ensureSeeded();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('账户管理（M3.11）', () {
    test('create 带卡号 → 库中加密存储（非明文）', () async {
      final a = await accounts.create(
        journalId: journalId,
        name: '储蓄卡A',
        type: 'savings',
        cardNo: '6222021234567890',
      );
      final row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(a.id)))
          .getSingle();
      expect(row.cardNoEnc, isNotNull);
      expect(row.cardNoEnc, isNot(contains('6222')));
    });

    test('update 改名/类型/停用 → load 反映', () async {
      final a = await accounts.create(
          journalId: journalId, name: '现金', type: 'cash');
      await accounts.update(a.id, name: '现金账户', type: 'ewallet', active: false);
      await accounts.load();
      final brief = accounts.state.firstWhere((x) => x.id == a.id);
      expect(brief.name, '现金账户');
      expect(brief.type, 'ewallet');
      expect(brief.active, false);
    });

    test('toggleActive 往返', () async {
      final a = await accounts.create(
          journalId: journalId, name: '卡B', type: 'savings');
      await accounts.toggleActive(a.id);
      await accounts.load();
      expect(accounts.state.firstWhere((x) => x.id == a.id).active, false);
      await accounts.toggleActive(a.id);
      await accounts.load();
      expect(accounts.state.firstWhere((x) => x.id == a.id).active, true);
    });

    test('有流水禁删 / 空账户可删', () async {
      final a = await accounts.create(journalId: journalId, name: '禁删',
          type: 'cash', initialBalance: 100000000);
      final catId = await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              journalId: journalId,
              name: '餐饮',
              type: 'expense',
            ),
          );
      await tx.add(
        journalId: journalId,
        accountId: a.id,
        type: 'expense',
        amount: 1000,
        categoryId: catId,
        datetime: DateTime.now(),
        note: '测试',
      );
      await expectLater(accounts.delete(a.id), throwsStateError);
      final b = await accounts.create(
          journalId: journalId, name: '空', type: 'cash');
      await accounts.delete(b.id);
      await accounts.load();
      expect(accounts.state.any((x) => x.id == b.id), false);
    });
  });
}