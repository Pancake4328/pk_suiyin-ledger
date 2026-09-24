import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/category_top_aggregator.dart';

/// 二十八期 F1：分类可改父级（移动）——核心逻辑与不变式回归。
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
  late int journalId;
  late int accountId;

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
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    await auth.register('reparent-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
        ));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Category> cat(String name,
          {int? parent, String type = 'expense'}) =>
      categories.create(
        journalId: journalId,
        parentId: parent,
        name: name,
        type: type,
      );

  Future<Category> row(int id) async => (db.select(db.categories)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<void> insertTx(int amount, int? categoryId, {String type = 'expense'}) {
    return db.into(db.transactions).insert(TransactionsCompanion.insert(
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

  /// 当前分类 id 集合（移动不新建 / 不删除）。
  Future<Set<int>> allIds() async =>
      (await db.select(db.categories).get()).map((c) => c.id).toSet();

  /// 流水「身份」快照（移动只改父子关系，流水一行都不该动）。
  Future<List<String>> txSnapshot() async {
    final rows = await (db.select(db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    return [
      for (final t in rows) '${t.id}:${t.categoryId}:${t.amount}:${t.type}',
    ];
  }

  group('移动：位置与后代跟随', () {
    test('同级移动：父级改变，新同级排序落在末尾', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id); // 饮食 下第 1 个
      final traffic = await cat('交通');
      final subway = await cat('地铁', parent: traffic.id); // 交通 下 sort 0

      await categories.moveToParent(milkTea.id, traffic.id);

      final moved = await row(milkTea.id);
      expect(moved.parentId, traffic.id);
      expect(moved.sort, 1, reason: '已有一个 sort=0 的地铁，应追加到末尾');
      final subwayRow = await row(subway.id);
      expect(subwayRow.sort, 0);
    });

    test('后代跟随：移动父分类，其子 / 孙 parentId 不变、仍在原父下', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);
      final traffic = await cat('交通');

      await categories.moveToParent(milkTea.id, traffic.id);

      expect((await row(milkTea.id)).parentId, traffic.id);
      expect((await row(mixue.id)).parentId, milkTea.id, reason: '孙分类随父移动');
      await categories.load();
      final trafficNode = categories.state
          .firstWhere((n) => n.category.id == traffic.id);
      final milkTeaNode = trafficNode.children
          .firstWhere((n) => n.category.id == milkTea.id);
      expect(milkTeaNode.children.single.category.id, mixue.id);
    });

    test('升到顶级：parentId 置空、排在顶级末尾', () async {
      final food = await cat('饮食');
      final traffic = await cat('交通');
      final milkTea = await cat('奶茶', parent: food.id);

      await categories.moveToParent(milkTea.id, null);

      final moved = await row(milkTea.id);
      expect(moved.parentId, isNull);
      expect(moved.sort, 2, reason: '顶级已有饮食/交通，追加到末尾');
      await categories.load();
      expect(
        categories.state.map((n) => n.category.id).toList(),
        [food.id, traffic.id, milkTea.id],
      );
    });

    test('跨级下放：顶级分类挂到另一个一级下，其后代随之加深', () async {
      final food = await cat('饮食');
      final traffic = await cat('交通');
      final subway = await cat('地铁', parent: traffic.id);

      await categories.moveToParent(traffic.id, food.id);

      expect((await row(traffic.id)).parentId, food.id);
      expect((await row(subway.id)).parentId, traffic.id, reason: '后代跟随');
      await categories.load();
      final foodNode =
          categories.state.firstWhere((n) => n.category.id == food.id);
      final trafficNode = foodNode.children
          .firstWhere((n) => n.category.id == traffic.id);
      expect(trafficNode.children.single.category.id, subway.id);
    });
  });

  group('移动：三重校验', () {
    test('同类型：支出挂到收入父级 / 收入挂到支出父级均被拒', () async {
      final food = await cat('饮食');
      final salary = await cat('工资', type: 'income');

      await expectLater(
        categories.moveToParent(food.id, salary.id),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', '子分类类型必须与父分类一致')),
      );
      await expectLater(
        categories.moveToParent(salary.id, food.id),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', '子分类类型必须与父分类一致')),
      );
      expect((await row(food.id)).parentId, isNull);
      expect((await row(salary.id)).parentId, isNull);
    });

    test('深度上限：自身或后代移动后超过三级 → 拒绝并说明原因', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      await cat('蜜雪冰城', parent: milkTea.id); // 3 级
      final traffic = await cat('交通');
      final subway = await cat('地铁', parent: traffic.id); // 2 级

      // 奶茶（子树高 2）挂到 2 级「地铁」下 → 奶茶 3 级、蜜雪 4 级。
      await expectLater(
        categories.moveToParent(milkTea.id, subway.id),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', '移动到该父级后会超过三级分类')),
      );
      expect((await row(milkTea.id)).parentId, food.id, reason: '拒绝后不落库');
    });

    test('深度边界：无后代的三级分类挂到二级下照常放行', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);
      final traffic = await cat('交通');
      final subway = await cat('地铁', parent: traffic.id);

      await categories.moveToParent(mixue.id, subway.id);

      expect((await row(mixue.id)).parentId, subway.id);
    });

    test('禁成环：挂到自己 / 自己的后代下均被拒', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);

      await expectLater(
        categories.moveToParent(food.id, food.id),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', '不能把分类移动到它自己或它的子分类下')),
      );
      await expectLater(
        categories.moveToParent(food.id, mixue.id),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', '不能把分类移动到它自己或它的子分类下')),
      );
      expect((await row(food.id)).parentId, isNull);
    });

    test('父分类不存在 → 拒绝', () async {
      final food = await cat('饮食');
      await expectLater(
        categories.moveToParent(food.id, 999999),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', '父分类不存在')),
      );
    });
  });

  group('移动：数据与口径不变', () {
    test('流水一行不动、分类总数不变（只改父子关系）', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);
      await cat('水果', parent: food.id);
      await insertTx(100, mixue.id);
      await insertTx(50, milkTea.id);

      final idsBefore = await allIds();
      final txBefore = await txSnapshot();

      await categories.moveToParent(mixue.id, food.id);

      expect(await allIds(), idsBefore, reason: '不新建 / 不删除分类');
      expect(await txSnapshot(), txBefore, reason: '流水只引用分类 id，不被改动');
      expect((await row(mixue.id)).parentId, food.id);
    });

    test('同顶级祖先内移动：顶级归并金额与覆盖集合不变', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);
      final fruit = await cat('水果', parent: food.id);
      await insertTx(100, mixue.id);
      await insertTx(50, milkTea.id);
      await insertTx(30, fruit.id);

      final start = DateTime(2026, 8, 1);
      final end = DateTime(2026, 9, 1).subtract(const Duration(microseconds: 1));
      Future<List<CategoryTopSummary>> sum() =>
          CategoryTopAggregator.sumByTopCategory(
            db,
            journalId: journalId,
            type: 'expense',
            start: start,
            end: end,
          );

      final before = await sum();
      // 把蜜雪冰城从奶茶上提到饮食下：顶级祖先不变（仍是饮食）。
      await categories.moveToParent(mixue.id, food.id);
      final after = await sum();

      expect(after.length, before.length);
      expect(after.single.topCategoryId, food.id);
      expect(after.single.amount, before.single.amount);
      expect(after.single.amount, 180);
      expect(after.single.categoryIds, before.single.categoryIds);
    });

    test('spentThisPeriod：同顶级祖先内移动，父分类消耗金额不变', () async {
      final food = await cat('饮食');
      final milkTea = await cat('奶茶', parent: food.id);
      final mixue = await cat('蜜雪冰城', parent: milkTea.id);
      await insertTx(100, mixue.id);
      await insertTx(50, milkTea.id);

      final periodStart = DateTime(2026, 8, 1);
      Future<int> spent() => BudgetsController.spentThisPeriod(
            db,
            journalId: journalId,
            categoryIds: [food.id],
            period: BudgetPeriod.month,
            periodStart: periodStart,
          );

      final before = await spent();
      await categories.moveToParent(mixue.id, food.id);
      final after = await spent();

      expect(before, 150);
      expect(after, before, reason: '父分类 + 全部后代口径，内部搬家不影响消耗合计');
    });
  });
}
