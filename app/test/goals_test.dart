import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/goals/goals_controller.dart';
import 'package:bookkeeping_app/src/features/goals/goals_providers.dart';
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
  late CategoriesController categories;
  late GoalsController goals;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  Future<void> clearTables() async {
    await db.delete(db.goals).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await clearTables();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    goals = container.read(goalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('goal-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<int> createAccount(String name) async {
    final accounts = container.read(accountsControllerProvider.notifier);
    final account = await accounts.create(
      journalId: journalId,
      name: name,
      type: 'cash',
    );
    return account.id;
  }

  Future<int> createIncomeCategory(String name) async {
    final category = await categories.create(
      journalId: journalId,
      name: name,
      type: 'income',
    );
    return category.id;
  }

  /// 直接插入一笔流水（不建成对，简化转账场景）。
  Future<void> insertTx({
    required int accountId,
    required String type,
    required int amount,
    required String note,
  }) async {
    final now = DateTime.now();
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          datetime: now,
          note: Value(note),
          createdAt: now,
          updatedAt: now,
        ));
  }

  test('存钱目标进度：定向流水累计 + 干扰流水排除 + 达成 100%', () async {
    await register();
    final accountB = await createAccount('B');
    final goalId = await goals.create(
      journalId: journalId,
      name: '新手机',
      targetAmount: 100000,
      icon: '🎯',
      accountId: accountB,
    );
    expect(goalId, greaterThan(0));

    await categories.create(
      journalId: journalId,
      name: '目标',
      type: 'income',
    );

    // 三笔定向转入 B：income 20000 + transfer_in 30000 + income 10000
    await insertTx(
        accountId: accountB, type: 'income', amount: 20000, note: '存钱 #goal:$goalId');
    await insertTx(
        accountId: accountB, type: 'transfer_in', amount: 30000, note: '转存 #goal:$goalId');
    await insertTx(
        accountId: accountB, type: 'income', amount: 10000, note: '#goal:$goalId 10月');
    // 干扰流水：不命中
    await insertTx(
        accountId: accountB, type: 'income', amount: 5000, note: '普通收入');

    var progress = await GoalsController.progress(
      db,
      goalId,
      journalId: journalId,
      accountId: accountB,
    );
    expect(progress, 60000);
    expect(GoalsController.ratio(progress, 100000), closeTo(0.6, 0.001));

    // 再补一笔 40000 命中 → 达成
    await insertTx(
        accountId: accountB, type: 'income', amount: 40000, note: '存钱 #goal:$goalId');
    progress = await GoalsController.progress(
      db,
      goalId,
      journalId: journalId,
      accountId: accountB,
    );
    expect(progress, 100000);
    expect(GoalsController.ratio(progress, 100000), 1.0);
  });

  test('目标 CRUD：create 返回 id；update 改名后 load 反映；delete 后消失', () async {
    await register();
    final accountB = await createAccount('B');
    final goalId = await goals.create(
      journalId: journalId,
      name: '新手机',
      targetAmount: 200000,
      deadline: DateTime(2026, 12, 31),
      accountId: accountB,
    );
    await goals.load();
    expect(goals.state.single.id, goalId);
    expect(goals.state.single.name, '新手机');
    expect(goals.state.single.targetAmount, 200000);
    expect(goals.state.single.accountId, accountB);

    await goals.update(goalId, name: '笔记本电脑', targetAmount: 300000);
    await goals.load();
    expect(goals.state.single.name, '笔记本电脑');
    expect(goals.state.single.targetAmount, 300000);

    await goals.delete(goalId);
    await goals.load();
    expect(goals.state, isEmpty);
  });

  test('目标金额校验：<=0 或 过大 抛 StateError', () async {
    await register();
    await expectLater(
      goals.create(journalId: journalId, name: '非法', targetAmount: 0),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', '目标金额必须大于0'),
      ),
    );
    await expectLater(
      goals.create(journalId: journalId, name: '非法', targetAmount: 1000000000),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', '目标金额过大'),
      ),
    );
  });
}