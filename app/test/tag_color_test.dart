import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';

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

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    container = makeContainer();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  TagsController tags() => container.read(tagsControllerProvider.notifier);

  Future<Tag> readBack(int id) async => (await (db.select(db.tags)
        ..where((t) => t.id.equals(id)))
      .getSingle());

  group('标签颜色存取（二十三期 F7-3）', () {
    test('【1】create 指定颜色后读回一致', () async {
      final tag = await tags().create('餐饮', color: '#3E9C6D');

      expect(tag.color, '#3E9C6D');
      expect((await readBack(tag.id)).color, '#3E9C6D');
      expect(container.read(tagsControllerProvider).single.color, '#3E9C6D');
    });

    test('【2】update 颜色后读回已更新，其它字段不变', () async {
      final controller = tags();
      final created = await controller.create('餐饮', color: '#3E9C6D');

      final updated = await controller.update(created.id, color: '#C0654F');

      expect(updated.color, '#C0654F');
      expect(updated.name, created.name);
      expect(updated.sort, created.sort);
      final row = await readBack(created.id);
      expect(row.color, '#C0654F');
      expect(row.name, created.name);
    });

    test('【3】update(color: null) 表示不修改（保持原值）', () async {
      final controller = tags();
      final created = await controller.create('餐饮', color: '#3E9C6D');

      final updated = await controller.update(created.id, color: null);

      expect(updated.color, '#3E9C6D',
          reason: 'null 语义为 Value.absent，不清空也不改写');
      expect((await readBack(created.id)).color, '#3E9C6D');
    });

    test('【4】历史小写颜色原样保存，不做隐式改写', () async {
      final created = await tags().create('餐饮', color: '#3e9c6d');

      expect(created.color, '#3e9c6d');
      expect((await readBack(created.id)).color, '#3e9c6d');
    });

    test('【5】重新 load() 后颜色仍为持久化值', () async {
      final controller = tags();
      final created = await controller.create('餐饮', color: '#3E9C6D');
      await controller.update(created.id, color: '#C0654F');

      await controller.load();

      final loaded = container
          .read(tagsControllerProvider)
          .firstWhere((t) => t.id == created.id);
      expect(loaded.color, '#C0654F');
    });
  });
}
