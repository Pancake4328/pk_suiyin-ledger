import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/tx_query_service.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十七期 F5：内存 state 收敛（详情/编辑按 id 查库；刷新只回填首屏窗口）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int catId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('u', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(1000000000),
        ));
    catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId, name: '餐饮', type: 'expense'));
    // 400 条：300 条 2022 老数据 + 100 条 2026-10（当月）
    final rows = <TransactionsCompanion>[];
    for (var i = 0; i < 400; i++) {
      final old = i < 300;
      final at = old
          ? DateTime(2022, 1 + (i ~/ 28), 1 + (i % 28))
          : DateTime(2026, 10, 1 + (i % 27), 10);
      rows.add(TransactionsCompanion.insert(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 100 + i,
        categoryId: Value(catId),
        datetime: at,
        createdAt: at,
        updatedAt: at,
      ));
    }
    await db.batch((b) => b.insertAll(db.transactions, rows));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('byId：窗口外的历史流水也能按 id 取到（详情页刷新不依赖内存）', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    await c.loadInitial(limit: 50, now: DateTime(2026, 10, 15));
    final state = container.read(transactionsControllerProvider);
    expect(state.length, lessThanOrEqualTo(100), reason: '只加载首屏窗口');

    final old = await TxQueryService.query(
      db,
      journalId: journalId,
      limit: 1,
      cursorDatetime: DateTime(2022, 3, 1),
      cursorId: 1 << 30,
    );
    // 直接取一条 2022 的行 id
    final rows = await db.select(db.transactions).get();
    final oldRow = rows.firstWhere((r) => r.datetime.year == 2022);
    final brief = await TxQueryService.byId(db, oldRow.id);
    expect(brief, isNotNull);
    expect(brief!.id, oldRow.id);
    expect(old, isNotNull);
  });

  test('刷新只回填首屏窗口：loadInitial 反复调用，state 不膨胀', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    await c.loadInitial(limit: 50, now: DateTime(2026, 10, 15));
    final first = container.read(transactionsControllerProvider).length;
    await c.loadInitial(limit: 50, now: DateTime(2026, 10, 15));
    final second = container.read(transactionsControllerProvider).length;
    expect(second, first);
    expect(second, lessThan(400));
  });

  test('删除/更新走 id 与数据库：窗口外的行也能改', () async {
    final c = container.read(transactionsControllerProvider.notifier);
    await c.loadInitial(limit: 30, now: DateTime(2026, 10, 15));
    final all = await db.select(db.transactions).get();
    final oldRow = all.firstWhere((r) => r.datetime.year == 2022);

    await c.update(oldRow.id, amount: 88888);
    final updated = await TxQueryService.byId(db, oldRow.id);
    expect(updated!.amount, 88888);

    await c.delete(oldRow.id);
    expect(await TxQueryService.byId(db, oldRow.id), isNull);
  });

  test('回归锁：UI 层不再调用全量 load()（统一用 loadInitial）', () {
    final files = [
      'lib/src/features/transactions/tx_detail_screen.dart',
      'lib/src/features/transactions/ledger_screen.dart',
      'lib/src/features/transactions/quick_entry_screen.dart',
      'lib/src/features/home/home_screen.dart',
      'lib/src/features/shell/main_shell.dart',
      'lib/src/features/import_export/import_panel.dart',
    ];
    for (final f in files) {
      final src = File(f).readAsStringSync();
      expect(src.contains('transactionsControllerProvider.notifier).load()'),
          isFalse, reason: '$f 仍在调用全量 load()，应改用 loadInitial()');
    }
  });
}
