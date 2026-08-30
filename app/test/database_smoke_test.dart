import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:bookkeeping_app/src/data/database.dart';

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

  group('数据库建库写读冒烟测试', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting();
      await db.delete(db.users).go();
    });

    tearDown(() async {
      await db.close();
    });

    test('插入 Users -> 查询验证 -> 再插入 -> 删除', () async {
      final now = DateTime.now();

      final id1 = await db
          .into(db.users)
          .insert(UsersCompanion.insert(
            username: 't1',
            passwordEnc: 'enc-x',
            createdAt: now,
          ));

      final row1 = await (db.select(db.users)
            ..where((t) => t.id.equals(id1)))
          .getSingle();

      expect(row1.username, 't1');
      expect(row1.passwordEnc, 'enc-x');
      expect(row1.createdAt.difference(now).inSeconds, lessThanOrEqualTo(1));

      await db.into(db.users).insert(UsersCompanion.insert(
            username: 't2',
            passwordEnc: 'enc-y',
            createdAt: now,
          ));

      var count = await db.users.count().getSingle();
      expect(count, 2);

      await (db.delete(db.users)..where((t) => t.id.equals(id1))).go();

      count = await db.users.count().getSingle();
      expect(count, 1);
    });
  });
}