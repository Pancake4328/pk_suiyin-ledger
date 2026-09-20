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
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('sort-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  List<Tag> tags() => container.read(tagsControllerProvider);

  List<CategoryNode> categories() =>
      container.read(categoriesControllerProvider);

  List<String> tagNames() => tags().map((t) => t.name).toList();

  CategoryNode nodeOf(int id) =>
      categories().firstWhere((n) => n.category.id == id);

  List<int> childIdsOf(int id) =>
      nodeOf(id).children.map((n) => n.category.id).toList();

  group('排序顺序同步（二十一期 F3-3）', () {
    test('【1】标签 reorder 后，controller 读出顺序与传入顺序一致', () async {
      final controller = container.read(tagsControllerProvider.notifier);
      final a = await controller.create('A');
      final b = await controller.create('B');
      final c = await controller.create('C');
      expect(tagNames(), ['A', 'B', 'C'], reason: '初始按创建顺序');

      await controller.reorder([c.id, a.id, b.id]);

      expect(tagNames(), ['C', 'A', 'B']);
    });

    test('【2】reorder 后再新建标签，追加在末尾', () async {
      final controller = container.read(tagsControllerProvider.notifier);
      final a = await controller.create('A');
      final b = await controller.create('B');
      final c = await controller.create('C');
      await controller.reorder([c.id, a.id, b.id]);

      final d = await controller.create('D');

      expect(tagNames(), ['C', 'A', 'B', 'D']);
      expect(tags().last.id, d.id);
    });

    test('【3】分类 reorderSiblings 后，同一父级下顺序改变', () async {
      await register();
      final controller =
          container.read(categoriesControllerProvider.notifier);
      final p = await controller.create(
          journalId: journalId, name: 'P', type: 'expense');
      final c1 = await controller.create(
          journalId: journalId, parentId: p.id, name: 'C1', type: 'expense');
      final c2 = await controller.create(
          journalId: journalId, parentId: p.id, name: 'C2', type: 'expense');
      final c3 = await controller.create(
          journalId: journalId, parentId: p.id, name: 'C3', type: 'expense');
      expect(childIdsOf(p.id), [c1.id, c2.id, c3.id]);

      await controller.reorderSiblings(p.id, [c3.id, c1.id, c2.id]);

      expect(childIdsOf(p.id), [c3.id, c1.id, c2.id]);
    });

    test('【4】对 P1 子级重排，P2 子级顺序保持不变', () async {
      await register();
      final controller =
          container.read(categoriesControllerProvider.notifier);
      final p1 = await controller.create(
          journalId: journalId, name: 'P1', type: 'expense');
      final p2 = await controller.create(
          journalId: journalId, name: 'P2', type: 'expense');
      final a1 = await controller.create(
          journalId: journalId, parentId: p1.id, name: 'A1', type: 'expense');
      final a2 = await controller.create(
          journalId: journalId, parentId: p1.id, name: 'A2', type: 'expense');
      final b1 = await controller.create(
          journalId: journalId, parentId: p2.id, name: 'B1', type: 'expense');
      final b2 = await controller.create(
          journalId: journalId, parentId: p2.id, name: 'B2', type: 'expense');

      await controller.reorderSiblings(p1.id, [a2.id, a1.id]);

      expect(childIdsOf(p1.id), [a2.id, a1.id]);
      expect(childIdsOf(p2.id), [b1.id, b2.id], reason: '另一父级不受影响');
    });

    test('【5】顺序持久化：重新 load() 后顺序仍为新顺序', () async {
      final tagController = container.read(tagsControllerProvider.notifier);
      final a = await tagController.create('A');
      final b = await tagController.create('B');
      final c = await tagController.create('C');
      await tagController.reorder([c.id, a.id, b.id]);

      await tagController.load();

      expect(tagNames(), ['C', 'A', 'B'], reason: '标签顺序已写库');

      await register();
      final catController =
          container.read(categoriesControllerProvider.notifier);
      final p = await catController.create(
          journalId: journalId, name: 'P', type: 'expense');
      final c1 = await catController.create(
          journalId: journalId, parentId: p.id, name: 'C1', type: 'expense');
      final c2 = await catController.create(
          journalId: journalId, parentId: p.id, name: 'C2', type: 'expense');
      final c3 = await catController.create(
          journalId: journalId, parentId: p.id, name: 'C3', type: 'expense');
      await catController.reorderSiblings(p.id, [c3.id, c1.id, c2.id]);

      await catController.load();

      expect(childIdsOf(p.id), [c3.id, c1.id, c2.id], reason: '分类顺序已写库');
    });
  });
}
