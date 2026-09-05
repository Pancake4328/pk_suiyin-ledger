import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late AccountsController accounts;
  late CategoriesController categories;
  late TransactionsController tx;
  late int j1;
  late int j2;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    tx = container.read(transactionsControllerProvider.notifier);
    await auth.register('switch-user', 'pw123');
    await journals.load();
    j1 = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('账本切换联动（问题1/2/6）', () {
    test('切换账本后各数据 controller 联动重载', () async {
      // 新建账本 A（j2）
      await journals.create('账本A');
      await journals.load();
      j2 = journals.state.firstWhere((j) => j.name == '账本A').id;

      // 账本A：账户+分类+流水
      final catA = await categories.create(
          journalId: j2, name: '餐饮', type: 'expense');
      final acctA = await accounts.create(
          journalId: j2, name: 'A账户', type: 'cash', initialBalance: 100000000);
      await tx.add(
        journalId: j2,
        accountId: acctA.id,
        type: 'expense',
        amount: 1000,
        categoryId: catA.id,
        datetime: DateTime(2026, 8, 1),
        note: 'A流水',
      );

      // 默认账本：账户+流水
      final acctD = await accounts.create(
          journalId: j1, name: '默认账户', type: 'cash', initialBalance: 100000000);
      await tx.add(
        journalId: j1,
        accountId: acctD.id,
        type: 'expense',
        amount: 2000,
        datetime: DateTime(2026, 8, 2),
        note: '默认流水',
      );

      // 模拟切换（与修复后 onPressed 同款联动顺序）
      journals.setCurrentJournal(j2);
      await journals.load();
      await accounts.load();
      await tx.load();

      // 断言：数据已切到账本A
      expect(accounts.state.map((a) => a.name), contains('A账户'));
      expect(accounts.state.any((a) => a.name == '默认账户'), isFalse);
      expect(tx.state.map((t) => t.note), contains('A流水'));
      expect(tx.state.any((t) => t.note == '默认流水'), isFalse);
      expect(journals.currentJournalId, j2);
    });
  });
}