import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/features/goals/goals_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('目标进度：创建日→截止日区间内目标账户入账累计', () async {
    final db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.goals).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();

    final userId = await db.into(db.users).insert(UsersCompanion.insert(
          username: 'goal-user',
          passwordEnc: 'x',
          createdAt: DateTime.now(),
        ));
    final journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: userId,
          name: '账本',
          createdAt: DateTime.now(),
        ));
    final accountA = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: 'A',
          type: 'savings',
        ));
    final accountB = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: 'B',
          type: 'cash',
        ));
    final now = DateTime.now();
    final goalId = await db.into(db.goals).insert(GoalsCompanion.insert(
          journalId: journalId,
          name: '目标',
          targetAmount: 10000,
          accountId: Value(accountA),
          createdAt: Value(now),
          deadline: Value(now.add(const Duration(days: 30))),
        ));

    // A 账户区间内入账 → 计入
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountA,
          type: 'income',
          amount: 3000,
          datetime: now.add(const Duration(days: 5)),
          createdAt: now,
          updatedAt: now,
          version: const Value(1),
        ));
    // A 账户区间外（截止日后）→ 不计
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountA,
          type: 'income',
          amount: 7000,
          datetime: now.add(const Duration(days: 31)),
          createdAt: now,
          updatedAt: now,
          version: const Value(1),
        ));
    // B 账户（非目标账户）→ 不计
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountB,
          type: 'income',
          amount: 9999,
          datetime: now.add(const Duration(days: 10)),
          createdAt: now,
          updatedAt: now,
          version: const Value(1),
        ));

    final p = await GoalsController.progress(
      db,
      goalId,
      journalId: journalId,
      accountId: accountA,
    );
    expect(p, 3000);

    await db.close();
  });
}