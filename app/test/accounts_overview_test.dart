import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/balance_calculator.dart';
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/reports/accounts_overview.dart';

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
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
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
    await auth.register('overview-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<Account> createAccount({
    String name = '测试账户',
    String type = 'cash',
    int initialBalance = 0,
    String icon = '💳',
    String? color,
  }) async {
    return container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: name,
          type: type,
          initialBalance: initialBalance,
          icon: icon,
          color: color,
        );
  }

  Future<void> insertTx(
    int accountId, {
    required String type,
    required int amount,
  }) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          datetime: DateTime.now(),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ));
    await recalcAccountBalance(db, accountId);
  }

  Future<void> setActive(int accountId, bool active) async {
    await container
        .read(accountsControllerProvider.notifier)
        .update(accountId, active: active);
  }

  group('账户一览（M2.4）', () {
    test('compute：总资产=活跃账户余额之和，停用不计入', () async {
      await register();

      final a = await createAccount(name: '现金', type: 'cash', initialBalance: 10000);
      final b = await createAccount(name: '储蓄卡', type: 'bank', initialBalance: 20000);
      final c = await createAccount(name: '信用卡', type: 'credit', initialBalance: 0);
      await setActive(c.id, false);

      await insertTx(a.id, type: 'expense', amount: 3000);
      await insertTx(b.id, type: 'income', amount: 5000);

      final data = await AccountsOverviewData.compute(db, journalId: journalId);

      expect(data.totalActive, 7000 + 25000);
      expect(data.totalActive, 32000);
      expect(data.accounts, hasLength(3));
    });

    test('accounts 列表含全部账户（含停用），停用账户显示标记且余额为 0', () async {
      await register();

      final a = await createAccount(name: '现金', type: 'cash', initialBalance: 10000);
      final b = await createAccount(name: '储蓄卡', type: 'bank', initialBalance: 20000);
      final c = await createAccount(name: '信用卡', type: 'credit', initialBalance: 0);
      await setActive(c.id, false);

      await insertTx(a.id, type: 'expense', amount: 3000);
      await insertTx(b.id, type: 'income', amount: 5000);

      final data = await AccountsOverviewData.compute(db, journalId: journalId);

      final names = data.accounts.map((x) => x.name).toList();
      expect(names, containsAll(['现金', '储蓄卡', '信用卡']));

      final active = data.accounts.where((x) => x.active).toList();
      expect(active, hasLength(2));
      expect(active.map((x) => x.name), containsAll(['现金', '储蓄卡']));

      final cRow = data.accounts.firstWhere((x) => x.name == '信用卡');
      expect(cRow.active, isFalse);
      expect(cRow.balance, 0);
    });

    test('停用账户余额不计入总资产', () async {
      await register();

      final a = await createAccount(name: '现金', type: 'cash', initialBalance: 10000);
      final c = await createAccount(name: '信用卡', type: 'credit', initialBalance: 8000);
      await insertTx(a.id, type: 'expense', amount: 3000);
      await setActive(c.id, false);

      final data = await AccountsOverviewData.compute(db, journalId: journalId);

      expect(data.totalActive, 7000);
    });

    test('无账户时 accounts 为空、totalActive 为 0', () async {
      await register();

      final data = await AccountsOverviewData.compute(db, journalId: journalId);

      expect(data.accounts, isEmpty);
      expect(data.totalActive, 0);
    });
  });
}