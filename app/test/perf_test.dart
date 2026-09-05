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
import 'package:bookkeeping_app/src/shared/report_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late AccountsController accounts;
  late CategoriesController categories;
  late TransactionsController tx;
  late int journalId;
  late int accountId;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
    ]);
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    tx = container.read(transactionsControllerProvider.notifier);
    await auth.register('perf-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    await categories.ensureSeeded();
    final account = await accounts.create(journalId: journalId, name: '现金',
        type: 'cash', initialBalance: 100000000);
    accountId = account.id;
    final category = await categories.create(
        journalId: journalId, name: '餐饮', type: 'expense');
    categoryId = category.id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('性能分页（M4.3）', () {
    test('load(limit:50) 只返回 50 条；offset 翻页取下一批', () async {
      for (var i = 0; i < 120; i++) {
        await tx.add(
          journalId: journalId,
          accountId: accountId,
          type: 'expense',
          amount: i + 1,
          categoryId: categoryId,
          datetime: DateTime(2026, 1, 1).add(Duration(minutes: i)),
          note: '流水$i',
        );
      }
      await tx.load(limit: 50);
      expect(tx.state.length, 50);
      await tx.load(limit: 50, offset: 50);
      expect(tx.state.length, 50);
      await tx.load(limit: 50, offset: 100);
      expect(tx.state.length, 20); // 余下 20 条
      await tx.load(); // 全量兼容
      expect(tx.state.length, 120);
    });

    test('报表缓存：命中返回同值；清空后失效', () async {
      reportCache.clear();
      var computes = 0;
      Future<int> computeOne() async {
        computes++;
        return 42;
      }

      final key1 = reportCacheKey('summary', journalId, month: 1);
      final key2 = reportCacheKey('summary', journalId + 999, month: 1);
      expect(await cachedReportAggregate<int>(key1, computeOne), 42);
      expect(await cachedReportAggregate<int>(key1, computeOne), 42);
      expect(computes, 1); // 命中，未重复计算
      await cachedReportAggregate<int>(key2, computeOne);
      expect(computes, 2); // 不同 key 未命中
      reportCache.clear();
      await cachedReportAggregate<int>(key1, computeOne);
      expect(computes, 3); // 清空后失效，重新计算
    });
  });
}