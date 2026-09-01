import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_controller.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_providers.dart';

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
  late TransactionsController transactions;
  late AccountsController accounts;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  Future<void> clearAll() async {
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await clearAll();
    container = makeContainer();
    transactions = container.read(transactionsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    await container.read(authControllerProvider.notifier).register('u', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> createAccount(String name, {int initial = 0}) async {
    final account = await accounts.create(
      journalId: journalId,
      name: name,
      type: 'savings',
      initialBalance: initial,
    );
    return account.id;
  }

  test('转账：成对流水 + 余额联动（转出-转入）', () async {
    final fromId = await createAccount('A', initial: 10000);
    final toId = await createAccount('B');

    await transactions.transfer(
      journalId: journalId,
      fromAccountId: fromId,
      toAccountId: toId,
      amount: 3000,
      datetime: DateTime.now(),
      note: '转到B',
    );
    await transactions.load();

    final pairs = transactions.state
        .where((t) => t.type == 'transfer_out' || t.type == 'transfer_in')
        .toList();
    expect(pairs.length, 2);
    // 同一 pairId
    expect(pairs[0].transferPairId, isNotNull);
    expect(pairs[0].transferPairId, pairs[1].transferPairId);

    await accounts.load();
    final from = accounts.state.firstWhere((a) => a.id == fromId);
    final to = accounts.state.firstWhere((a) => a.id == toId);
    expect(from.balance, 7000); // 10000 - 3000
    expect(to.balance, 3000); // 0 + 3000
  });

  test('转账：同账户/金额非法 抛 StateError', () async {
    final aId = await createAccount('A');
    final bId = await createAccount('B');
    final now = DateTime.now();

    await expectLater(
      transactions.transfer(
          journalId: journalId,
          fromAccountId: aId,
          toAccountId: aId,
          amount: 100,
          datetime: now),
      throwsA(isA<StateError>().having(
          (e) => e.message, 'message', '转出与转入账户不能相同')),
    );
    await expectLater(
      transactions.transfer(
          journalId: journalId,
          fromAccountId: aId,
          toAccountId: bId,
          amount: 0,
          datetime: now),
      throwsA(isA<StateError>().having(
          (e) => e.message, 'message', '转账金额必须大于0')),
    );
  });

  test('转账：删除任一笔成对删除 + 余额回滚', () async {
    final fromId = await createAccount('A', initial: 10000);
    final toId = await createAccount('B');

    await transactions.transfer(
      journalId: journalId,
      fromAccountId: fromId,
      toAccountId: toId,
      amount: 3000,
      datetime: DateTime.now(),
    );
    await transactions.load();
    final outTx =
        transactions.state.firstWhere((t) => t.type == 'transfer_out');

    await transactions.delete(outTx.id);

    await accounts.load();
    final from = accounts.state.firstWhere((a) => a.id == fromId);
    final to = accounts.state.firstWhere((a) => a.id == toId);
    expect(from.balance, 10000);
    expect(to.balance, 0);
  });
}