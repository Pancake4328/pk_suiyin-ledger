import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/features/transactions/transfer_service.dart';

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
  late int journalId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: 1,
          name: '测试账本',
          icon: const Value('📒'),
          createdAt: DateTime.now(),
        ));
  });

  tearDown(() async {
    await db.close();
  });

  Future<Account> createAccount({
    String name = '现金',
    int initialBalance = 0,
  }) async {
    final id = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: name,
          type: 'cash',
          initialBalance: Value(initialBalance),
          balance: Value(initialBalance),
          icon: const Value('💳'),
        ));
    return (await (db.select(db.accounts)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<int> accountBalance(int accountId) async {
    final row = await (db.select(db.accounts)
          ..where((t) => t.id.equals(accountId)))
        .getSingle();
    return row.balance;
  }

  group('转账服务（M1.9）', () {
    test('成功转账 5000 分：A 减 B 加，两条成对流水', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 10000);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);
      final dt = DateTime(2026, 5, 1, 10);

      final pairId = await service.transfer(
        fromAccountId: a.id,
        toAccountId: b.id,
        amount: 5000,
        datetime: dt,
        note: '转账',
      );

      expect(pairId, isPositive);
      expect(await accountBalance(a.id), 10000 - 5000);
      expect(await accountBalance(b.id), 5000);
      final rows = await (db.select(db.transactions)
            ..where((t) => t.transferPairId.equals(pairId)))
          .get();
      expect(rows, hasLength(2));
      final out = rows.singleWhere((t) => t.type == 'transfer_out');
      final in_ = rows.singleWhere((t) => t.type == 'transfer_in');
      expect(out.accountId, a.id);
      expect(in_.accountId, b.id);
      expect(out.transferPairId, pairId);
      expect(in_.transferPairId, pairId);
      expect(out.amount, 5000);
      expect(in_.amount, 5000);
      expect(out.note, '转账');
      expect(in_.datetime, dt);
    });

    test('余额不足：拒绝且无残留流水（事务回滚）', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 30);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);

      await expectLater(
        service.transfer(
          fromAccountId: a.id,
          toAccountId: b.id,
          amount: 50,
        ),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '转出账户余额不足'),
        ),
      );
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await accountBalance(a.id), 30);
      expect(await accountBalance(b.id), 0);
    });

    test('转给自己 → 拒绝', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 100);
      final service = TransferService(db);

      await expectLater(
        service.transfer(
          fromAccountId: a.id,
          toAccountId: a.id,
          amount: 10,
        ),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '不能转账到同一账户'),
        ),
      );
    });

    test('amount=0 → 转账金额必须大于0', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 100);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);

      await expectLater(
        service.transfer(
          fromAccountId: a.id,
          toAccountId: b.id,
          amount: 0,
        ),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', '转账金额必须大于0'),
        ),
      );
    });

    test('deleteTransfer：成对删除、余额恢复原状', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 10000);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);

      final pairId = await service.transfer(
        fromAccountId: a.id,
        toAccountId: b.id,
        amount: 5000,
      );
      expect(await accountBalance(a.id), 5000);
      expect(await accountBalance(b.id), 5000);

      await service.deleteTransfer(pairId);

      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await accountBalance(a.id), 10000);
      expect(await accountBalance(b.id), 0);
    });

    test('事务原子性：中途异常自动回滚，余额不变', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 10000);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);

      // 测试注入手段：直接删掉 B（无任何流水，删除被允许）。
      // 之后 transfer 中途引用已不存在的 B → 触发外键违反异常。
      await (db.delete(db.accounts)..where((t) => t.id.equals(b.id))).go();

      await expectLater(
        service.transfer(
          fromAccountId: a.id,
          toAccountId: b.id,
          amount: 3000,
          note: '注入',
        ),
        throwsA(isA<StateError>()),
      );

      // 失败被整体回滚：该 pairId 无任何残留流水（整表为空）。
      expect(await db.select(db.transactions).get(), isEmpty);
      // A 的余额未被减扣。
      expect(await accountBalance(a.id), 10000);
    });

    test('listTransfers 分组：两笔转账 → 2 组，字段齐全', () async {
      final a = await createAccount(name: '钱包A', initialBalance: 50000);
      final b = await createAccount(name: '银行B');
      final service = TransferService(db);

      final pair1 = await service.transfer(
        fromAccountId: a.id,
        toAccountId: b.id,
        amount: 10000,
        datetime: DateTime(2026, 5, 1),
        note: '第一笔',
      );
      final pair2 = await service.transfer(
        fromAccountId: b.id,
        toAccountId: a.id,
        amount: 3000,
        datetime: DateTime(2026, 5, 2),
        note: '第二笔',
      );

      final groups = await service.listTransfers(journalId: journalId);

      expect(groups, hasLength(2));
      final g1 = groups.singleWhere((g) => g.pairId == pair1);
      expect(g1.fromAccountId, a.id);
      expect(g1.fromName, '钱包A');
      expect(g1.toAccountId, b.id);
      expect(g1.toName, '银行B');
      expect(g1.amount, 10000);
      expect(g1.note, '第一笔');
      expect(g1.datetime, DateTime(2026, 5, 1));
      final g2 = groups.singleWhere((g) => g.pairId == pair2);
      expect(g2.fromName, '银行B');
      expect(g2.toName, '钱包A');
      expect(g2.amount, 3000);
      expect(g2.note, '第二笔');
    });
  });
}