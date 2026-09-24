import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/balance_calculator.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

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
  late AccountsController accounts;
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
    accounts = container.read(accountsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('acct-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<Account> createAccount({
    String name = '测试账户',
    String type = 'cash',
    int initialBalance = 0,
    String icon = '💳',
    String? color,
    String? note,
    String? cardNo,
  }) async {
    return accounts.create(
      journalId: journalId,
      name: name,
      type: type,
      initialBalance: initialBalance,
      icon: icon,
      color: color,
      note: note,
      cardNo: cardNo,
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
  }

  group('账户模块（M1.6）', () {
    test('创建账户：cardNo 加密存储，displayCardNo 脱敏展示', () async {
      await register();

      final account = await createAccount(
        name: '储蓄卡',
        type: 'bank',
        cardNo: '6222888877771234',
      );

      final row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.cardNoEnc, isNotNull);
      expect(row.cardNoEnc, isNot('6222888877771234'));
      expect(accounts.displayCardNo(account), '6222********1234');

      final plain = await createAccount(name: '现金钱包', type: 'cash');
      expect(accounts.displayCardNo(plain), '');
    });

    test('新建账户 balance 初值 = initialBalance', () async {
      await register();

      final account = await createAccount(initialBalance: 20000);
      expect(account.balance, 20000);

      final row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.balance, 20000);
      expect(row.initialBalance, 20000);
    });

    test('expense 流水重算后 balance = init - amount', () async {
      await register();

      final account = await createAccount(initialBalance: 30000);
      await insertTx(account.id, type: 'expense', amount: 3500);

      final balance = await recalcAccountBalances(db, account.id);
      expect(balance, 26500);

      final row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.balance, 26500);
    });

    test('income/expense/transfer_in/transfer_out/adjust 按约定计算正确', () async {
      await register();

      final account = await createAccount(initialBalance: 50000);
      await insertTx(account.id, type: 'income', amount: 12000);
      await insertTx(account.id, type: 'expense', amount: 3000);
      await insertTx(account.id, type: 'transfer_out', amount: 8000);
      await insertTx(account.id, type: 'transfer_in', amount: 1000);
      await insertTx(account.id, type: 'adjust', amount: -500);

      // init + income - expense - transfer_out + transfer_in + adjust
      final balance = await recalcAccountBalances(db, account.id);
      expect(balance, 50000 + 12000 - 3000 - 8000 + 1000 - 500);
    });

    test('有流水的账户 delete → 抛 StateError(账户存在流水，禁止删除)', () async {
      await register();

      final account = await createAccount(name: '禁删账户');
      await insertTx(account.id, type: 'expense', amount: 100);

      await expectLater(
        accounts.delete(account.id),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '账户存在流水，禁止删除'),
        ),
      );
      final rows = await (db.select(db.accounts)
            ..where((t) => t.journalId.equals(journalId)))
          .get();
      expect(rows, hasLength(1));
    });

    test('空账户 delete 成功；toggleActive 生效', () async {
      await register();

      final account = await createAccount(name: '待删账户');

      await accounts.toggleActive(account.id);
      var row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.active, isFalse);

      await accounts.toggleActive(account.id);
      row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.active, isTrue);

      await accounts.delete(account.id);
      final rows = await (db.select(db.accounts)
            ..where((t) => t.journalId.equals(journalId)))
          .get();
      expect(rows, isEmpty);
    });
  });

  group('账户卡面（二十八期 F2）', () {
    test('create 带 cardFace → 落库且 AccountBrief 读出', () async {
      await register();
      final face = Uint8List.fromList([1, 2, 3, 4, 5]);

      final account = await accounts.create(
        journalId: journalId,
        name: '卡面账户',
        type: 'savings',
        cardFace: face,
      );

      final row = await (db.select(db.accounts)
            ..where((t) => t.id.equals(account.id)))
          .getSingle();
      expect(row.cardFace, face);
      expect(accounts.state.firstWhere((a) => a.id == account.id).cardFace, face);
    });

    test('update 换卡面 / 移除卡面 / 不传则保持原值', () async {
      await register();
      final faceA = Uint8List.fromList([10, 20, 30]);
      final faceB = Uint8List.fromList([40, 50, 60]);
      final a = await accounts.create(
          journalId: journalId, name: 'A', type: 'cash', cardFace: faceA);

      // 不传 cardFace（且 clear=false）：保持原值。
      await accounts.update(a.id, name: 'A2');
      expect((accounts.state.firstWhere((x) => x.id == a.id)).cardFace,
          faceA);

      // 换新卡面。
      await accounts.update(a.id, cardFace: faceB);
      expect((accounts.state.firstWhere((x) => x.id == a.id)).cardFace,
          faceB);

      // 移除卡面。
      await accounts.update(a.id, clearCardFace: true);
      expect(
          (accounts.state.firstWhere((x) => x.id == a.id)).cardFace,
          isNull);
    });
  });
}