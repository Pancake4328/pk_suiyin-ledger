import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drift/drift.dart' show Value;
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/shared/category_aggregator.dart';
import 'package:bookkeeping_app/src/shared/money_aggregator.dart';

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
  late int journalId;
  late int accountId;
  late int foodId;
  late int trafficId;
  late int salaryId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('pie-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(journalId: journalId, name: '现金', type: 'cash');
    accountId = account.id;
  }

  Future<void> createCategories() async {
    final c = container.read(categoriesControllerProvider.notifier);
    foodId = (await c.create(
            journalId: journalId,
            name: '餐饮',
            type: 'expense',
          ))
        .id;
    trafficId = (await c.create(
            journalId: journalId,
            name: '交通',
            type: 'expense',
          ))
        .id;
    salaryId = (await c.create(
            journalId: journalId,
            name: '工资',
            type: 'income',
          ))
        .id;
  }

  Future<void> insertTx(
    String type,
    int amount,
    DateTime datetime, {
    int? categoryId,
  }) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          categoryId: categoryId == null ? const Value.absent() : Value(categoryId),
          datetime: datetime,
          createdAt: datetime,
          updatedAt: datetime,
        ));
  }

  Future<void> seedData({bool withUncategorized = false}) async {
    // 当月 8 月：餐饮 3 笔合计 15000、交通 2 笔合计 8000（expense）。
    await insertTx('expense', 5000, DateTime(2026, 8, 3, 12),
        categoryId: foodId);
    await insertTx('expense', 6000, DateTime(2026, 8, 10, 12),
        categoryId: foodId);
    await insertTx('expense', 4000, DateTime(2026, 8, 20, 12),
        categoryId: foodId);
    await insertTx('expense', 5000, DateTime(2026, 8, 5, 12),
        categoryId: trafficId);
    await insertTx('expense', 3000, DateTime(2026, 8, 15, 12),
        categoryId: trafficId);
    if (withUncategorized) {
      // 无分类支出（adjust/转账）应被排除（仅用于排除用例，不参与交叉验证）。
      await insertTx('expense', 9000, DateTime(2026, 8, 8, 12));
    }
    // 工资 1 笔合计 50000（income）。
    await insertTx('income', 50000, DateTime(2026, 8, 25, 9),
        categoryId: salaryId);
    // 上月也有餐饮支出，不应计入当月。
    await insertTx('expense', 7777, DateTime(2026, 7, 3, 12),
        categoryId: foodId);
  }

  DateTime monthEnd(DateTime month) =>
      DateTime(month.year, month.month + 1, 1)
          .subtract(const Duration(microseconds: 1));

  group('分类占比聚合（M2.2）', () {
    test('sumByCategory(expense)：按分类分组且排除收入/无分类/上月', () async {
      await register();
      await createCategories();
      await seedData(withUncategorized: true);

      final aug = await CategoryAggregator.sumByCategory(
        db,
        journalId: journalId,
        type: 'expense',
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      expect(aug, {foodId: 15000, trafficId: 8000});
    });

    test('sumByCategory(income)：只统计工资分类', () async {
      await register();
      await createCategories();
      await seedData();

      final aug = await CategoryAggregator.sumByCategory(
        db,
        journalId: journalId,
        type: 'income',
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      expect(aug, {salaryId: 50000});
    });

    test('sumWithNames：占比总和=总支出（与 MoneyAggregator 交叉验证）', () async {
      await register();
      await createCategories();
      await seedData();

      final items = await CategoryAggregator.sumWithNames(
        db,
        journalId: journalId,
        type: 'expense',
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      final total = items.fold<int>(0, (sum, item) => sum + item.amount);
      expect(total, 23000);

      final byType = await MoneyAggregator.sumByType(
        db,
        journalId: journalId,
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      expect(byType['expense'], 23000);
      expect(total, byType['expense']);

      expect(items.map((e) => e.name), ['餐饮', '交通']);
    });

    test('sumWithNames：分类已删除时名称兜底「已删除分类」', () async {
      await register();
      await createCategories();
      await seedData();

      await (db.delete(db.categories)..where((t) => t.id.equals(trafficId))).go();
      final items = await CategoryAggregator.sumWithNames(
        db,
        journalId: journalId,
        type: 'expense',
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      expect(items.length, 2);
      final food = items.firstWhere((e) => e.categoryId == foodId);
      final traffic = items.firstWhere((e) => e.categoryId == trafficId);
      expect(food.name, '餐饮');
      expect(traffic.name, '已删除分类');
    });

    test('空数据：无数据月份返回空 map', () async {
      await register();
      await createCategories();
      await seedData();

      final sep = await CategoryAggregator.sumByCategory(
        db,
        journalId: journalId,
        type: 'expense',
        start: DateTime(2026, 9, 1),
        end: monthEnd(DateTime(2026, 9)),
      );
      expect(sep, isEmpty);

      final sepItems = await CategoryAggregator.sumWithNames(
        db,
        journalId: journalId,
        type: 'expense',
        start: DateTime(2026, 9, 1),
        end: monthEnd(DateTime(2026, 9)),
      );
      expect(sepItems, isEmpty);
    });
  });
}