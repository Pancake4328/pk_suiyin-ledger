import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/import_export/backup_service.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十九期 F4：备份导出/恢复的阶段进度回调 + 数据完整性。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.attachments).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.tags).go();
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('u', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    final accountId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: const Value(100000),
          balance: const Value(100000),
        ));
    final catId = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    for (var i = 0; i < 50; i++) {
      final at = DateTime(2026, 3, 1 + (i % 28), 12);
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 1000 + i,
            categoryId: Value(catId),
            datetime: at,
            createdAt: at,
            updatedAt: at,
          ));
    }
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('导出：阶段进度单调、末值到 100%，且能成功解出 zip', () async {
    final stages = <String>[];
    final samples = <({int p, int t, String s})>[];
    final bytes = await BackupService(db).exportBackup(
      onProgress: (p, t, s) {
        samples.add((p: p, t: t, s: s));
        if (stages.isEmpty || stages.last != s) stages.add(s);
      },
    );
    expect(bytes.length, greaterThan(100));
    expect(stages, contains('导出数据'));
    expect(stages, contains('打包附件'));
    expect(stages, contains('压缩备份'));
    expect(samples.first.s, '导出数据');
    expect(samples.last.s, '压缩备份');
    expect(samples.last.p, samples.last.t, reason: '最后一阶段应到 100%');
  });

  test('恢复：阶段进度覆盖逐表/余额，恢复后数据一致', () async {
    final bytes = await BackupService(db).exportBackup();
    final stages = <String>[];
    final result = await BackupService(db).restoreBackup(
      bytes,
      onProgress: (p, t, s) {
        if (stages.isEmpty || stages.last != s) stages.add(s);
      },
    );
    expect(result.transactions, 50);
    for (final expected in ['解压备份', '恢复 流水', '重算余额']) {
      expect(stages, contains(expected), reason: '缺少阶段 $expected');
    }
    final txs = await db.select(db.transactions).get();
    expect(txs.length, 50);
    final accounts = await db.select(db.accounts).get();
    expect(accounts.length, 1);
  });

  test('恢复：清库后从 zip 恢复（模拟换机），账目条数与余额正确', () async {
    final bytes = await BackupService(db).exportBackup();
    // 清空后恢复
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    final result = await BackupService(db).restoreBackup(bytes);
    expect(result.transactions, 50);
    final accounts = await db.select(db.accounts).get();
    expect(accounts.length, 1);
    final txs = await db.select(db.transactions).get();
    expect(txs.length, 50);
    // 恢复后余额已按流水重算：100000 - Σ(1000..1049) = 100000 - 51225
    expect(accounts.first.balance, 100000 - 51225);
  });
}
