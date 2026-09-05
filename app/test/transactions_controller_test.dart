import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_providers.dart';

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
  late AuthController auth;
  late JournalsController journals;
  late CategoriesController categories;
  late TransactionsController transactions;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    transactions = container.read(transactionsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('tx-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    await categories.ensureSeeded();
  }

  Future<Account> createAccount({int initialBalance = 0}) async {
    final accounts = container.read(accountsControllerProvider.notifier);
    return accounts.create(
      journalId: journalId,
      name: '现金钱包',
      type: 'cash',
      initialBalance: initialBalance,
    );
  }

  Future<Category> findCategory(String name, String type) async {
    final rows = await (db.select(db.categories)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    return rows.singleWhere((c) => c.type == type && c.name == name);
  }

  Future<int> accountBalance(int accountId) async {
    final row = await (db.select(db.accounts)..where((t) => t.id.equals(accountId)))
        .getSingle();
    return row.balance;
  }

  Future<int> txTagCount(int txId) async {
    return (await (db.select(db.txTags)..where((t) => t.txId.equals(txId)))
        .get())
        .length;
  }

  Future<Tag> createTag(String name) async {
    return container.read(tagsControllerProvider.notifier).create(name);
  }

  group('流水模块（M1.8）', () {
    test('add expense：写入列表且账户余额减对应金额', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);
      final category = await findCategory('餐饮', 'expense');

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3500,
        categoryId: category.id,
        datetime: DateTime(2026, 1, 1, 12),
        note: '午饭',
      );

      expect(tx.id, isPositive);
      expect(tx.amount, 3500);
      expect(tx.categoryId, category.id);
      expect(tx.version, 1);
      await transactions.load();
      expect(transactions.state, hasLength(1));
      expect(transactions.state.first.amount, 3500);
      expect(await accountBalance(account.id), 100000000 - 3500);
    });

    test('add income：写入列表且账户余额增加', () async {
      await register();
      final account = await createAccount();
      final category = await findCategory('工资', 'income');

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'income',
        amount: 20000,
        categoryId: category.id,
        datetime: DateTime(2026, 1, 2, 9),
      );

      expect(tx.type, 'income');
      await transactions.load();
      expect(transactions.state, hasLength(1));
      expect(transactions.state.first.type, 'income');
      expect(await accountBalance(account.id), 20000);
    });

    test('add adjust：amount 带符号，负值即调减余额', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'adjust',
        amount: -5000,
        datetime: DateTime(2026, 1, 3, 10),
      );

      expect(tx.type, 'adjust');
      expect(tx.amount, -5000);
      await transactions.load();
      expect(transactions.state, hasLength(1));
      expect(await accountBalance(account.id), 100000000 - 5000);
    });

    test('add 校验：amount=0 → 金额必须大于0；超 9 位 → 金额过大', () async {
      await register();
      final account = await createAccount();
      final category = await findCategory('餐饮', 'expense');

      await expectLater(
        transactions.add(
          journalId: journalId,
          accountId: account.id,
          type: 'expense',
          amount: 0,
          categoryId: category.id,
          datetime: DateTime(2026, 1, 4),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', '金额必须大于0')),
      );
      await expectLater(
        transactions.add(
          journalId: journalId,
          accountId: account.id,
          type: 'expense',
          amount: 1000000000,
          categoryId: category.id,
          datetime: DateTime(2026, 1, 4),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', '金额过大')),
      );
      await transactions.load();
      expect(transactions.state, isEmpty);
      expect(await accountBalance(account.id), 0);
    });

    test('add 校验：收入分类用于支出 → 分类与类型不匹配', () async {
      await register();
      final account = await createAccount();
      final category = await findCategory('工资', 'income');

      await expectLater(
        transactions.add(
          journalId: journalId,
          accountId: account.id,
          type: 'expense',
          amount: 100,
          categoryId: category.id,
          datetime: DateTime(2026, 1, 4),
        ),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '分类与类型不匹配'),
        ),
      );
      await transactions.load();
      expect(transactions.state, isEmpty);
    });

    test('delete：删除流水后余额回滚', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);
      final category = await findCategory('餐饮', 'expense');

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3000,
        categoryId: category.id,
        datetime: DateTime(2026, 1, 5, 18),
      );
      expect(await accountBalance(account.id), 100000000 - 3000);

      await transactions.delete(tx.id);

      await transactions.load();
      expect(transactions.state, isEmpty);
      expect(await accountBalance(account.id), 100000000);
    });

    test('update 金额：余额重算正确，version 递增', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);
      final category = await findCategory('餐饮', 'expense');

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3500,
        categoryId: category.id,
        datetime: DateTime(2026, 1, 6, 12),
      );
      expect(await accountBalance(account.id), 100000000 - 3500);

      await transactions.update(tx.id, amount: 4000);

      final row = await (db.select(db.transactions)
            ..where((t) => t.id.equals(tx.id)))
          .getSingle();
      expect(row.amount, 4000);
      expect(row.version, 2);
      expect(await accountBalance(account.id), 100000000 - 4000);
    });

    test('带 2 个 tag 的流水：TxTags 写入，删除后清除', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);
      final category = await findCategory('娱乐', 'expense');
      final tag1 = await createTag('重要');
      final tag2 = await createTag('周末');

      final tx = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 500,
        categoryId: category.id,
        datetime: DateTime(2026, 1, 7, 20),
        tagIds: [tag1.id, tag2.id],
      );

      expect(await txTagCount(tx.id), 2);

      await transactions.delete(tx.id);

      expect(await txTagCount(tx.id), 0);
    });

    test('列表按时间倒序：最新在前', () async {
      await register();
      final account = await createAccount(initialBalance: 100000000);
      final category = await findCategory('餐饮', 'expense');
      final t1 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 100,
        categoryId: category.id,
        datetime: DateTime(2026, 8, 1),
        note: '最早',
      );
      final t2 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 200,
        categoryId: category.id,
        datetime: DateTime(2026, 8, 15),
        note: '中间',
      );
      final t3 = await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 300,
        categoryId: category.id,
        datetime: DateTime(2026, 8, 29),
        note: '最新',
      );

      await transactions.load();
      expect(transactions.state, hasLength(3));
      expect(transactions.state[0].id, t3.id);
      expect(transactions.state[1].id, t2.id);
      expect(transactions.state[2].id, t1.id);
      expect(
        transactions.state.map((t) => t.datetime).toList(),
        [DateTime(2026, 8, 29), DateTime(2026, 8, 15), DateTime(2026, 8, 1)],
      );
    });
  });

  group('账户余额禁负（T1c）', () {
    test('初始余额 0 账户支出 1 元 → 抛 StateError，余额不变', () async {
      await register();
      final account = await createAccount();
      final category = await findCategory('餐饮', 'expense');

      await expectLater(
        transactions.add(
          journalId: journalId,
          accountId: account.id,
          type: 'expense',
          amount: 100,
          categoryId: category.id,
          datetime: DateTime(2026, 9, 1, 12),
        ),
        throwsA(isA<StateError>()),
      );
      await transactions.load();
      expect(transactions.state, isEmpty);
      expect(await accountBalance(account.id), 0);
    });

    test('转出超余额 → 抛 StateError，余额不变', () async {
      await register();
      final from = await createAccount();
      final to = await createAccount();

      await expectLater(
        transactions.transfer(
          journalId: journalId,
          fromAccountId: from.id,
          toAccountId: to.id,
          amount: 100,
          datetime: DateTime(2026, 9, 1, 12),
        ),
        throwsA(isA<StateError>()),
      );
      await transactions.load();
      expect(transactions.state, isEmpty);
      expect(await accountBalance(from.id), 0);
      expect(await accountBalance(to.id), 0);
    });
  });
}
