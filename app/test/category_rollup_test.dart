import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/reports/category_pie_chart.dart';
import 'package:suiyin_ledger/src/shared/category_display.dart';
import 'package:suiyin_ledger/src/shared/category_top_aggregator.dart';
import 'package:suiyin_ledger/src/shared/money_aggregator.dart';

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
  late int journalId;
  late int accountId;
  late int foodId; // 1 一级：饮食
  late int milkTeaId; // 2 二级：奶茶（父 = 饮食）
  late int mixueId; // 3 三级：蜜雪冰城（父 = 奶茶）
  late int trafficId; // 4 一级：交通

  final start = DateTime(2026, 8, 1);
  final end = DateTime(2026, 9, 1).subtract(const Duration(microseconds: 1));

  setUp(() async {
    db = AppDatabase.forTesting();
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: 1,
          name: '默认账本',
          createdAt: DateTime.now(),
        ));
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
        ));

    foodId = await _insertCategory(db, journalId, '饮食', 'expense');
    milkTeaId = await _insertCategory(
      db,
      journalId,
      '奶茶',
      'expense',
      parentId: foodId,
    );
    mixueId = await _insertCategory(
      db,
      journalId,
      '蜜雪冰城',
      'expense',
      parentId: milkTeaId,
    );
    trafficId = await _insertCategory(db, journalId, '交通', 'expense');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertTx(String type, int amount, [int? categoryId]) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          categoryId:
              categoryId == null ? const Value.absent() : Value(categoryId),
          datetime: DateTime(2026, 8, 15, 12),
          createdAt: DateTime(2026, 8, 15, 12),
          updatedAt: DateTime(2026, 8, 15, 12),
        ));
  }

  /// 与任务一致的种子：支出 100 挂三级、50 挂二级、30 挂一级；收入 200 挂一级。
  Future<void> seed() async {
    await insertTx('expense', 100, mixueId); // id=3 三级
    await insertTx('expense', 50, milkTeaId); // id=2 二级
    await insertTx('expense', 30, trafficId); // id=4 一级
    await insertTx('income', 200, foodId); // id=1 一级
  }

  /// 「一级分类统计」卡片口径（includeUncategorized 默认 false）。
  Future<List<CategoryTopSummary>> sum(
    String type, {
    bool includeUncategorized = false,
  }) =>
      CategoryTopAggregator.sumByTopCategory(
        db,
        journalId: journalId,
        type: type,
        start: start,
        end: end,
        includeUncategorized: includeUncategorized,
      );

  /// 饼图数据源（与卡片同源，另含「未分类」）。
  Future<List<CategoryPieRow>> pie(String type) => loadCategoryPieRows(
        db,
        journalId: journalId,
        type: type,
        start: start,
        end: end,
      );

  test('【1】归并结果只含一级条目：id 为 1/4，不含子(2)、孙(3)', () async {
    await seed();
    final result = await sum('expense');
    expect(result.map((e) => e.topCategoryId).toSet(), {foodId, trafficId});
    expect(result.map((e) => e.topCategoryId), isNot(contains(milkTeaId)));
    expect(result.map((e) => e.topCategoryId), isNot(contains(mixueId)));
  });

  test('【2】餐饮一级支出合计 == 150（三级 100 + 二级 50 归并）', () async {
    await seed();
    final result = await sum('expense');
    final food = result.firstWhere((e) => e.topCategoryId == foodId);
    expect(food.amount, 150);
    // 归并来源应含一级自身 + 全部后代（供钻取过滤）。
    expect(food.categoryIds, {foodId, milkTeaId, mixueId});
  });

  test('【3】一级收入 == 200', () async {
    await seed();
    final result = await sum('income');
    expect(result.length, 1);
    expect(result.single.topCategoryId, foodId);
    expect(result.single.amount, 200);
  });

  test('【4】占比：交通 == 30/180，餐饮 == 150/180', () async {
    await seed();
    final result = await sum('expense');
    final total = result.fold<int>(0, (s, e) => s + e.amount);
    expect(total, 180);
    final food = result.firstWhere((e) => e.topCategoryId == foodId);
    final traffic = result.firstWhere((e) => e.topCategoryId == trafficId);
    expect(traffic.amount / total, 30 / (150 + 30));
    expect(food.amount / total, 150 / 180);
  });

  test('【5】空树 / 空流水 → 结果为空且不抛异常', () async {
    // 空流水（有分类树）
    expect(await sum('expense'), isEmpty);
    expect(await sum('income'), isEmpty);

    // 空树（无分类）且无流水
    await db.delete(db.categories).go();
    expect(await sum('expense'), isEmpty);
  });

  test('【6】完整类名：buildCategoryPathNames(树)[3] == 饮食-奶茶-蜜雪冰城', () {
    final roots = <CategoryNode>[
      CategoryNode(_cat(foodId, '饮食'), [
        CategoryNode(_cat(milkTeaId, '奶茶'), [
          CategoryNode(_cat(mixueId, '蜜雪冰城'), const []),
        ]),
      ]),
      CategoryNode(_cat(trafficId, '交通'), const []),
    ];
    final names = buildCategoryPathNames(roots);
    expect(names[mixueId], '饮食-奶茶-蜜雪冰城');
    expect(names[foodId], '饮食');
    expect(names[trafficId], '交通');
  });

  test('【7】饼图只含一级 + 未分类：三级/二级归入一级，无分类不丢弃', () async {
    await seed();
    await insertTx('expense', 20); // 无分类归属支出
    final rows = await pie('expense');

    // 只出现一级分类（1/4）与「未分类」哨兵，不含二级(2)/三级(3)。
    expect(
      rows.map((e) => e.categoryId).toSet(),
      {foodId, trafficId, CategoryTopAggregator.uncategorizedId},
    );
    expect(rows.map((e) => e.categoryId), isNot(contains(milkTeaId)));
    expect(rows.map((e) => e.categoryId), isNot(contains(mixueId)));

    // 三级 100 + 二级 50 归入一级「饮食」=150；一级交通=30。
    expect(rows.firstWhere((e) => e.categoryId == foodId).amount, 150);
    expect(rows.firstWhere((e) => e.categoryId == trafficId).amount, 30);

    final unc = rows
        .firstWhere((e) => e.categoryId == CategoryTopAggregator.uncategorizedId);
    expect(unc.name, '未分类');
    expect(unc.amount, 20);
  });

  test('【8】占比之和 = 区间全部支出合计（含未分类），与 MoneyAggregator 一致', () async {
    await seed();
    await insertTx('expense', 20);
    final rows = await pie('expense');
    final total = rows.fold<int>(0, (s, e) => s + e.amount);
    final byType = await MoneyAggregator.sumByType(
      db,
      journalId: journalId,
      start: start,
      end: end,
    );
    expect(total, byType['expense']);
    expect(total, 200);
    final ratioSum = rows.fold<double>(0, (s, e) => s + e.amount / total);
    expect(ratioSum, closeTo(1.0, 1e-9));
  });

  test('【9】饼图一级项与「一级分类统计」逐项一致（同源同口径）', () async {
    await seed();
    await insertTx('expense', 20);
    final card = await sum('expense'); // 统计卡：不含未分类
    final rows = await pie('expense');
    final pieTop = rows
        .where((e) => e.categoryId != CategoryTopAggregator.uncategorizedId)
        .toList();
    expect(pieTop.length, card.length);
    for (final c in card) {
      final p = pieTop.firstWhere((e) => e.categoryId == c.topCategoryId);
      expect(p.amount, c.amount, reason: '一级分类「${c.name}」金额应与统计卡一致');
      expect(p.name, c.name);
    }
  });

  test('【10】无无分类归属流水时，饼图不产生「未分类」', () async {
    await seed();
    final rows = await pie('expense');
    expect(
      rows.any((e) => e.categoryId == CategoryTopAggregator.uncategorizedId),
      isFalse,
    );
    // 与统计卡完全一致（金额序列）。
    final card = await sum('expense');
    expect(
        rows.map((e) => e.amount).toList(), card.map((e) => e.amount).toList());
  });

  test('【11】分类被删除后，其流水归入「未分类」，不静默丢弃', () async {
    await insertTx('expense', 30, trafficId);
    await (db.delete(db.categories)..where((t) => t.id.equals(trafficId))).go();
    final rows = await pie('expense');
    expect(rows.length, 1);
    expect(rows.single.categoryId, CategoryTopAggregator.uncategorizedId);
    expect(rows.single.amount, 30);
  });

  test('【12】空数据：饼图（含未分类口径）返回空且不抛异常', () async {
    expect(await pie('expense'), isEmpty);
  });
}

Future<int> _insertCategory(
  AppDatabase db,
  int journalId,
  String name,
  String type, {
  int? parentId,
}) {
  return db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId,
        name: name,
        type: type,
        parentId: Value(parentId),
      ));
}

Category _cat(int id, String name) => Category(
      id: id,
      journalId: 1,
      name: name,
      icon: 'x',
      sort: id,
      type: 'expense',
    );
