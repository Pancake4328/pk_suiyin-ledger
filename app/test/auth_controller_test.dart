import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';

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

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.users).go();
  });

  tearDown(() async {
    await db.close();
  });

  group('本地登录模块（M1.4）', () {
    test('注册成功 → isLoggedIn true，会话持久化', () async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authControllerProvider.notifier);
      await notifier.register('alice', 'pass123');

      expect(container.read(authControllerProvider).isLoggedIn, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('auth_user_id'), isNotNull);
    });

    test('重复注册同名 → 抛 StateError(用户名已存在)', () async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authControllerProvider.notifier);
      await notifier.register('bob', 'pw1');

      await expectLater(
        notifier.register('bob', 'pw2'),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', '用户名已存在'),
        ),
      );
    });

    test('注册后登出 → isLoggedIn false', () async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authControllerProvider.notifier);
      await notifier.register('carol', 'pw1');
      expect(container.read(authControllerProvider).isLoggedIn, isTrue);

      await notifier.logout();
      expect(container.read(authControllerProvider).isLoggedIn, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('auth_user_id'), isNull);
    });

    test('登出后正确密码登录成功；错误密码抛 StateError', () async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authControllerProvider.notifier);
      await notifier.register('dave', 'right-pw');
      await notifier.logout();

      await notifier.login('dave', 'right-pw');
      expect(container.read(authControllerProvider).isLoggedIn, isTrue);

      await notifier.logout();
      await expectLater(
        notifier.login('dave', 'wrong-pw'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            '用户名或密码错误',
          ),
        ),
      );
      expect(container.read(authControllerProvider).isLoggedIn, isFalse);
    });

    test('restoreSession：重建容器后恢复登录态', () async {
      final c1 = makeContainer();
      await c1.read(authControllerProvider.notifier).register('eve', 'pw123');
      expect(c1.read(authControllerProvider).isLoggedIn, isTrue);
      c1.dispose();

      final c2 = makeContainer();
      addTearDown(c2.dispose);
      await c2.read(authControllerProvider.notifier).restoreSession();
      expect(c2.read(authControllerProvider).isLoggedIn, isTrue);
    });
  });
}