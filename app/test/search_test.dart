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
import 'package:bookkeeping_app/src/shared/transaction_search.dart';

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
  late CategoriesController categories;
  late TransactionsController transactions;
  late int journalId;

  late int accountA;
  late int accountB;
  late int diningId;
  late int trafficId;
  late int travelTagId; // 出差

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.tags).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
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
    await auth.register('search-user', 'pw123');
    await journals.load();
    await categories.ensureSeeded();
    journalId = journals.currentJournalId!;
  }

  Future<int> createAccount(String name) async {
    final accounts = container.read(accountsControllerProvider.notifier);
    final account = await accounts.create(journalId: journalId, name: name,
        type: 'cash', initialBalance: 100000000);
    return account.id;
  }

  Future<int> createCategory(String name, String type) async {
    final category = await categories.create(
      journalId: journalId,
      name: name,
      icon: '🏷️',
      type: type,
    );
    return category.id;
  }

  Future<int> createTag(String name) async {
    final tag = await container
        .read(tagsControllerProvider.notifier)
        .create(name);
    return tag.id;
  }

  Future<void> addTx({
    required int accountId,
    String type = 'expense',
    int? categoryId,
    required int amount,
    required DateTime datetime,
    String note = '',
    List<int>? tagIds,
  }) async {
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: type,
      amount: amount,
      categoryId: categoryId,
      datetime: datetime,
      note: note,
      tagIds: tagIds,
    );
  }

  Future<List<SearchResultRow>> search(SearchCriteria criteria) =>
      TransactionSearch.search(db, criteria);

  DateTime d1() => DateTime(2026, 8, 1);
  DateTime day(int day, [int h = 0]) => DateTime(2026, 8, day, h);
  DateTime endDay(int day) => DateTime(2026, 8, day, 23, 59, 59);

  // 造数：12 笔，覆盖 note/分类/标签/金额/时间/类型混合。
  Future<void> seedData() async {
    accountA = await createAccount('现金钱包');
    accountB = await createAccount('招商银行卡');
    diningId = await createCategory('餐饮', 'expense');
    trafficId = await createCategory('交通', 'expense');
    final income = await (db.select(db.categories)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    final workId = income.firstWhere((c) => c.type == 'income').id;
    travelTagId = await createTag('出差');

    await addTx(
        accountId: accountA,
        categoryId: diningId,
        amount: 8000,
        datetime: day(2, 12),
        note: '午餐');
    await addTx(
        accountId: accountA,
        categoryId: diningId,
        amount: 5000,
        datetime: day(12, 12),
        note: '午餐');
    await addTx(
        accountId: accountB,
        categoryId: diningId,
        amount: 40000,
        datetime: day(18, 19),
        note: '团建聚餐');
    await addTx(
        accountId: accountA,
        categoryId: trafficId,
        amount: 30000,
        datetime: day(5, 8),
        note: '高铁',
        tagIds: [travelTagId]);
    await addTx(
        accountId: accountB,
        categoryId: trafficId,
        amount: 20000,
        datetime: day(19, 22),
        note: '打车',
        tagIds: [travelTagId]);
    await addTx(
        accountId: accountA,
        categoryId: trafficId,
        amount: 3000,
        datetime: day(9, 9),
        note: '地铁');
    await addTx(
        accountId: accountB,
        type: 'income',
        categoryId: workId,
        amount: 120000,
        datetime: day(3, 10),
        note: '工资入账');
    await addTx(
        accountId: accountA,
        type: 'income',
        amount: 50000,
        datetime: day(21, 15),
        note: '退款');
    await addTx(
        accountId: accountB,
        categoryId: trafficId,
        amount: 3200,
        datetime: day(1, 7),
        note: '公交');
    await addTx(
        accountId: accountA,
        amount: 50100,
        datetime: day(25, 20),
        note: '零食');
    await addTx(
        accountId: accountB,
        type: 'income',
        amount: 25000,
        datetime: day(28, 16),
        note: '理财收益');
    await addTx(
        accountId: accountA,
        categoryId: trafficId,
        amount: 2500,
        datetime: day(26, 18),
        note: '停车');
  }

  group('流水搜索（M2.6）', () {
    test('keyword=午餐 → 2 笔（备注命中）', () async {
      await register();
      await seedData();
      final rows =
          await search(SearchCriteria(journalId: journalId, keyword: '午餐'));
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.note).toSet(), {'午餐'});
    });

    test('keyword=餐饮 → 3 笔（分类名命中）', () async {
      await register();
      await seedData();
      final rows =
          await search(SearchCriteria(journalId: journalId, keyword: '餐饮'));
      expect(rows, hasLength(3));
      expect(rows.every((r) => r.categoryName == '餐饮'), isTrue);
    });

    test('keyword=出差 → 2 笔（标签名命中）', () async {
      await register();
      await seedData();
      final rows =
          await search(SearchCriteria(journalId: journalId, keyword: '出差'));
      expect(rows, hasLength(2));
      expect(rows.every((r) => r.tags.contains('出差')), isTrue);
    });

    test('时间区间 08-01~08-15 → 6 笔', () async {
      await register();
      await seedData();
      final rows = await search(SearchCriteria(
          journalId: journalId, start: d1(), end: endDay(15)));
      expect(rows, hasLength(6));
      expect(
        rows.every(
            (r) => !r.datetime.isBefore(d1()) && !r.datetime.isAfter(endDay(15))),
        isTrue,
      );
    });

    test('金额区间 3000~50000 分 → 9 笔', () async {
      await register();
      await seedData();
      final rows = await search(SearchCriteria(
          journalId: journalId, minAmount: 3000, maxAmount: 50000));
      expect(rows, hasLength(9));
      expect(rows.every((r) => r.amount >= 3000 && r.amount <= 50000), isTrue);
    });

    test('账户 A 过滤 → 7 笔', () async {
      await register();
      await seedData();
      final rows = await search(
          SearchCriteria(journalId: journalId, accountId: accountA));
      expect(rows, hasLength(7));
      expect(rows.every((r) => r.accountId == accountA), isTrue);
    });

    test('categoryId=餐饮 → 3 笔', () async {
      await register();
      await seedData();
      final rows = await search(
          SearchCriteria(journalId: journalId, categoryId: diningId));
      expect(rows, hasLength(3));
      expect(rows.every((r) => r.categoryId == diningId), isTrue);
    });

    test('tagId=出差 → 2 笔', () async {
      await register();
      await seedData();
      final rows = await search(
          SearchCriteria(journalId: journalId, tagId: travelTagId));
      expect(rows, hasLength(2));
      expect(rows.every((r) => r.tags.contains('出差')), isTrue);
    });

    test('type=expense → 9 笔（只支出）', () async {
      await register();
      await seedData();
      final rows = await search(
          SearchCriteria(journalId: journalId, type: 'expense'));
      expect(rows, hasLength(9));
      expect(rows.every((r) => r.type == 'expense'), isTrue);
    });

    test('组合 keyword+category+minAmount → 精确命中 1 笔', () async {
      await register();
      await seedData();
      final rows = await search(SearchCriteria(
          journalId: journalId,
          keyword: '午餐',
          categoryId: diningId,
          minAmount: 6000));
      expect(rows, hasLength(1));
      expect(rows.single.amount, 8000);
      expect(rows.single.note, '午餐');
    });

    test('组合 时间区间+账户+类型 → 精确命中 3 笔', () async {
      await register();
      await seedData();
      final rows = await search(SearchCriteria(
          journalId: journalId,
          start: d1(),
          end: endDay(10),
          accountId: accountA,
          type: 'expense'));
      expect(rows, hasLength(3));
      expect(rows.every((r) => r.accountId == accountA), isTrue);
      expect(rows.every((r) => r.type == 'expense'), isTrue);
      expect(rows.map((r) => r.amount).toSet(), {8000, 30000, 3000});
    });

    test('全条件查：12 笔且按 datetime 倒序（最新在前）', () async {
      await register();
      await seedData();
      final rows =
          await search(SearchCriteria(journalId: journalId));
      expect(rows, hasLength(12));
      for (var i = 1; i < rows.length; i++) {
        final prev = rows[i - 1].datetime;
        final curr = rows[i].datetime;
        expect(
          curr.isBefore(prev) || (curr == prev && rows[i].id < rows[i - 1].id),
          isTrue,
        );
      }
      expect(rows.first.datetime, day(28, 16));
      expect(rows.first.note, '理财收益');
    });
  });
}