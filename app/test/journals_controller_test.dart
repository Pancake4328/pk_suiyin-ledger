import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';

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
  late int userId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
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

  Future<void> register(String username) async {
    await auth.register(username, 'pw123');
    final user = container.read(authControllerProvider).currentUser;
    userId = user!.id;
  }

  Future<void> loadJournals() async {
    await journals.load();
  }

  group('账本模块（M1.5）', () {
    test('注册用户后自动存在「默认账本」且 isDefault=true', () async {
      await register('alice');

      final rows = await (db.select(db.journals)
            ..where((t) => t.ownerUserId.equals(userId)))
          .get();
      expect(rows, hasLength(1));
      expect(rows.first.name, '默认账本');
      expect(rows.first.icon, '📒');
      expect(rows.first.isDefault, isTrue);

      await loadJournals();
      final list = container.read(journalsControllerProvider);
      expect(list, hasLength(1));
      expect(list.single.isDefault, isTrue);
    });

    test('再建两个账本 → 列表 3 个；新账本 isDefault 保持原默认', () async {
      await register('bob');

      final a = await journals.create('账本 A');
      final b = await journals.create('账本 B');

      await loadJournals();
      final list = container.read(journalsControllerProvider);
      expect(list, hasLength(3));
      expect(a.isDefault, isFalse);
      expect(b.isDefault, isFalse);
      final defaults = list.where((j) => j.isDefault);
      expect(defaults, hasLength(1));
      expect(defaults.single.name, '默认账本');
    });

    test('setDefault 切换后，原默认 isDefault=false、新默认 true', () async {
      await register('carol');

      final a = await journals.create('账本 A');

      await journals.update(a.id, isDefault: true);

      final rows = await (db.select(db.journals)
            ..where((t) => t.ownerUserId.equals(userId)))
          .get();
      for (final row in rows) {
        if (row.id == a.id) {
          expect(row.isDefault, isTrue);
        } else {
          expect(row.isDefault, isFalse);
        }
      }
    });

    test('给某账本加账户/流水后 delete → 抛 StateError(账本非空，禁止删除)', () async {
      await register('dave');

      final created = await journals.create('非空账本');
      await journals.create('空账本');

      await db.into(db.accounts).insert(AccountsCompanion.insert(
            journalId: created.id,
            name: '现金',
            type: 'cash',
          ));

      await expectLater(
        journals.delete(created.id),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            '账本非空，禁止删除',
          ),
        ),
      );

      final account = await (db.select(db.accounts)
            ..where((t) => t.journalId.equals(created.id)))
          .getSingle();
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: created.id,
            accountId: account.id,
            type: 'expense',
            amount: 100,
            datetime: DateTime.now(),
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ));
      await expectLater(
        journals.delete(created.id),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            '账本非空，禁止删除',
          ),
        ),
      );
      final rows = await (db.select(db.journals)
            ..where((t) => t.ownerUserId.equals(userId)))
          .get();
      expect(rows, hasLength(3));
    });

    test('空账本 delete 成功', () async {
      await register('eve');

      final created = await journals.create('待删账本');
      await journals.delete(created.id);

      final rows = await (db.select(db.journals)
            ..where((t) => t.ownerUserId.equals(userId)))
          .get();
      expect(rows, hasLength(1));
      expect(rows.first.name, '默认账本');
    });
  });
}