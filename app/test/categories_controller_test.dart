import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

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
  late TagsController tags;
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
    tags = container.read(tagsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('cat-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<Category> findCategory(String name) async {
    final rows = await (db.select(db.categories)
          ..where((t) => t.journalId.equals(journalId))).get();
    final match = rows.where((t) => t.type == 'expense' && t.name == name).toList();
    expect(match, hasLength(1));
    return match.first;
  }

  

  group('分类模块（M1.7）', () {
    test('ensureSeeded 后默认分类存在 6 支出 + 3 收入', () async {
      await register();

      await categories.ensureSeeded();

      final rows = await (db.select(db.categories)
            ..where((t) => t.journalId.equals(journalId)))
          .get();
      expect(rows, hasLength(9));
      final expense = rows.where((c) => c.type == 'expense').toList();
      final income = rows.where((c) => c.type == 'income').toList();
      expect(expense, hasLength(6));
      expect(income, hasLength(3));
      expect(expense.map((c) => c.name),
          containsAll(['餐饮', '交通', '居住', '购物', '娱乐', '医疗']));
      expect(income.map((c) => c.name), containsAll(['工资', '理财', '其他收入']));
      expect(rows.every((c) => c.parentId == null), isTrue);
    });

    test('ensureSeeded 幂等：已有分类时不再重复插入', () async {
      await register();

      await categories.ensureSeeded();
      await categories.ensureSeeded();

      final rows = await (db.select(db.categories)
            ..where((t) => t.journalId.equals(journalId)))
          .get();
      expect(rows, hasLength(9));
    });

    test('建子分类成功；子分类 type 与父不一致 → 抛 StateError', () async {
      await register();
      await categories.ensureSeeded();

      final food = await findCategory('餐饮');
      final child = await categories.create(
        journalId: journalId,
        parentId: food.id,
        name: '早餐',
        type: 'expense',
      );
      expect(child.parentId, food.id);
      expect(child.type, 'expense');

      await expectLater(
        categories.create(
          journalId: journalId,
          parentId: food.id,
          name: '午餐',
          type: 'income',
        ),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '子分类类型必须与父分类一致'),
        ),
      );
      await categories.load();
      expect(categories.state, hasLength(9));
    });

    test('父链循环：把父分类的 parent 设为自己的子 → 抛 StateError(不能形成循环)', () async {
      await register();
      await categories.ensureSeeded();

      final food = await findCategory('餐饮');
      final breakfast = await categories.create(
        journalId: journalId,
        parentId: food.id,
        name: '早餐',
        type: 'expense',
      );

      await expectLater(
        categories.update(food.id, parentId: breakfast.id),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '不能形成循环'),
        ),
      );
      final row = await (db.select(db.categories)
            ..where((t) => t.id.equals(food.id)))
          .getSingle();
      expect(row.parentId, isNull);
    });

    test('删除无子分类的分类成功', () async {
      await register();
      await categories.ensureSeeded();

      final traffic = await findCategory('交通');

      await categories.delete(traffic.id);

      final after = await db.select(db.categories).get();
      expect(after.where((c) => c.id == traffic.id).isEmpty, isTrue);
      await categories.load();
      expect(categories.state, hasLength(8));
    });

    test('删除有子分类的分类 → 抛错且不删除', () async {
      await register();
      await categories.ensureSeeded();

      final food = await findCategory('餐饮');
      final breakfast = await categories.create(
        journalId: journalId,
        parentId: food.id,
        name: '早餐',
        type: 'expense',
      );
      expect(breakfast.parentId, food.id);

      final childCountBefore = (await db.select(db.categories).get()).length;
      await expectLater(
        categories.delete(food.id),
        throwsA(isA<StateError>()),
      );
      final after = await db.select(db.categories).get();
      expect(after.length, childCountBefore, reason: '分类数量不应变化');
      expect(after.where((c) => c.id == food.id).isNotEmpty, isTrue,
          reason: '父分类应仍然存在');
    });

    test('删除子分类成功（无子级）', () async {
      await register();
      await categories.ensureSeeded();

      final food = await findCategory('餐饮');
      final breakfast = await categories.create(
        journalId: journalId,
        parentId: food.id,
        name: '早餐',
        type: 'expense',
      );

      await categories.delete(breakfast.id);
      final after = await db.select(db.categories).get();
      expect(after.where((c) => c.id == breakfast.id).isEmpty, isTrue);
    });
  });

  group('标签模块（M1.7）', () {
    test('标签：创建成功', () async {
      await register();

      final tag = await tags.create('重要', color: '#ff5252');
      expect(tag.name, '重要');
      expect(tag.color, '#ff5252');

      await tags.load();
      expect(tags.state, hasLength(1));
    });

    test('标签：同名创建 → 抛 StateError(标签已存在)', () async {
      await register();
      await tags.create('聚餐');

      await expectLater(
        tags.create('聚餐'),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', '标签已存在'),
        ),
      );
      await tags.load();
      expect(tags.state, hasLength(1));
    });

    test('标签：删除成功', () async {
      await register();
      final tag = await tags.create('要删的标签');

      await tags.delete(tag.id);

      await tags.load();
      expect(tags.state, isEmpty);
    });
  });
}