import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/import_export/csv_parser.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十九期 F3：导入进度回调 + 取消 + 批量写库（口径不变）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;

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
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  List<Map<String, String>> rowsOf(int n) => [
        for (var i = 0; i < n; i++)
          {
            '账户': '现金',
            '类型': '支出',
            '金额(元)': '1.00',
            '日期': '2026-03-${((i % 28) + 1).toString().padLeft(2, '0')} 12:00',
            '分类': '餐饮',
            '备注': '第 $i 行',
          },
      ];

  test('进度回调：每 200 行一次且末值 == 总数', () async {
    final rows = rowsOf(1000);
    final reports = <int>[];
    final result = await CsvImporter(db).importRows(
      db,
      rows,
      journalId: journalId,
      onProgress: (p, total) {
        expect(total, 1000);
        reports.add(p);
      },
    );
    expect(result.ok, 1000);
    expect(reports, [200, 400, 600, 800, 1000]);
  });

  test('批量写库：1000 行全部落库，余额不变式通过', () async {
    final rows = rowsOf(1000);
    final result = await CsvImporter(db).importRows(db, rows, journalId: journalId);
    expect(result.ok, 1000);
    final txs = await db.select(db.transactions).get();
    expect(txs.length, 1000);
    final accounts = await db.select(db.accounts).get();
    expect(accounts.length, 1);
    expect(accounts.first.balance, 0 - 1000 * 100, reason: '10 元/行 × 1000 行');
  });

  test('取消：在行首生效，已写入的批保留、统计一致', () async {
    final rows = rowsOf(1000);
    var cancelled = false;
    var reports = 0;
    final result = await CsvImporter(db).importRows(
      db,
      rows,
      journalId: journalId,
      onProgress: (p, _) {
        reports++;
        if (p >= 200) cancelled = true; // 第一批后取消
      },
      isCancelled: () => cancelled,
    );
    expect(result.ok, 200, reason: '取消发生在第一批之后：只写入 200 行');
    expect(result.total, 1000);
    expect(reports, greaterThanOrEqualTo(1));
    final txs = await db.select(db.transactions).get();
    expect(txs.length, 200);
    // 已写入部分余额正确（无脏数据）
    final accounts = await db.select(db.accounts).get();
    expect(accounts.first.balance, -200 * 100);
  });

  test('跳过行不影响进度计数（总数按输入行数）', () async {
    final rows = rowsOf(500)
      ..add({'账户': '现金', '类型': '匿名', '金额(元)': 'x', '日期': 'bad', '分类': '', '备注': ''});
    final reports = <int>[];
    final result = await CsvImporter(db).importRows(
      db,
      rows,
      journalId: journalId,
      onProgress: (p, total) => reports.add(p),
    );
    expect(result.total, 501);
    expect(result.skipped, greaterThanOrEqualTo(1));
    expect(reports.last, 501);
  });
}
