import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/features/settings/wipe_service.dart';
import 'package:bookkeeping_app/src/features/transactions/attachment_store.dart';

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

  group('一键清除与自动备份（M4.1）', () {
    late AppDatabase db;
    late Directory tmpDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      tmpDir = await Directory.systemTemp.createTemp('wipe_test_');
    });

    tearDown(() async {
      await db.close();
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    });

    test('wipeAll：清空全部表 + 删除附件文件', () async {
      // 造数据：用户/账本/账户/分类/流水 + 附件
      await db.into(db.users).insert(UsersCompanion.insert(
            username: 'u',
            passwordEnc: 'x',
            createdAt: DateTime.now(),
          ));
      final journalId = await db.into(db.journals).insert(
            JournalsCompanion.insert(
              ownerUserId: 1,
              name: '账本',
              createdAt: DateTime.now(),
            ),
          );
      final accountId = await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              journalId: journalId,
              name: '现金',
              type: 'cash',
            ),
          );
      final catId = await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              journalId: journalId,
              name: '餐饮',
              type: 'expense',
            ),
          );
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 1000,
            categoryId: Value(catId),
            datetime: DateTime.now(),
            note: Value('n'),
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ));
      final attStore = AttachmentStore(db, dirProvider: () async => tmpDir.path);
      final att = await attStore.saveBytes(
          'a.png', Uint8List.fromList([1, 2, 3]));
      expect(await File(att.path).exists(), true);

      await WipeService(db).wipeAll();

      // 全表空
      expect(await (db.select(db.users)).get(), isEmpty);
      expect(await (db.select(db.journals)).get(), isEmpty);
      expect(await (db.select(db.accounts)).get(), isEmpty);
      expect(await (db.select(db.categories)).get(), isEmpty);
      expect(await (db.select(db.transactions)).get(), isEmpty);
      expect(await (db.select(db.attachments)).get(), isEmpty);
      // 附件文件已删
      expect(await File(att.path).exists(), false);
    });

    test('自动备份开关：默认关 / 开启后 runOnce 写文件并轮转保留 5 份', () async {
      expect(await AutoBackupService.isEnabled(), false);
      await AutoBackupService.setEnabled(true);
      expect(await AutoBackupService.isEnabled(), true);

      final service = AutoBackupService(db, dirProvider: () async => tmpDir.path);
      // 连续跑 7 次 → 轮转只留 5 份
      for (var i = 0; i < 7; i++) {
        await service.runOnce();
      }
      final files = tmpDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.zip'))
          .toList();
      expect(files.length, 5);

      // 关闭后 runOnce 不再写
      await AutoBackupService.setEnabled(false);
      final before = tmpDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.zip'))
          .length;
      await service.runOnce();
      final after = tmpDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.zip'))
          .length;
      expect(after, before);
    });
  });
}