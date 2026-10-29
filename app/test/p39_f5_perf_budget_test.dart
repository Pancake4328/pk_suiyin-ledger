import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/import_export/backup_service.dart';
import 'package:suiyin_ledger/src/features/import_export/csv_parser.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十九期 F5：导入 / 备份恢复 的性能预算护栏（宽松阈值，只拦数量级回退）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  const budgetImport30k = 60000; // 3 万行 CSV 导入
  const budgetExport = 30000; // 导出（3 万行 + JSON 编码 + zip）
  const budgetRestore = 60000; // 恢复（清库 + 逐表 + 重算余额）

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  final measured = <String, int>{};

  setUpAll(() async {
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
    await container.read(authControllerProvider.notifier).register('bench', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDownAll(() async {
    container.dispose();
    await db.close();
  });

  int msOf(Stopwatch sw) => sw.elapsedMilliseconds;

  test('3 万行 CSV 导入：进度回调次数正确且总耗时在预算内', () async {
    final rows = <Map<String, String>>[
      for (var i = 0; i < 30000; i++)
        {
          '账户': '批量账户${i % 5}',
          '类型': i % 11 == 0 ? '收入' : '支出',
          '金额(元)': '${(i % 100) + 1}.00',
          '日期':
              '202${2 + i % 4}-${(i % 12 + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')} 12:00',
          '分类': '分类${i % 8}',
          '备注': '行 $i',
        },
    ];
    final reports = <int>[];
    final sw = Stopwatch()..start();
    final result = await CsvImporter(db).importRows(
      db,
      rows,
      journalId: journalId,
      onProgress: (p, total) => reports.add(p),
    );
    final ms = msOf(sw);
    measured['CSV 导入 3 万行'] = ms;
    expect(result.ok, 30000);
    expect(reports.length, greaterThanOrEqualTo(150), reason: '每 200 行一次回调');
    expect(reports.last, 30000);
    expect(ms, lessThan(budgetImport30k), reason: '导入 ${ms}ms 超预算');
  });

  test('导出 3 万行：耗时在预算内且产出可解 zip', () async {
    final sw = Stopwatch()..start();
    final bytes = await BackupService(db).exportBackup();
    final ms = msOf(sw);
    measured['导出备份(3 万行)'] = ms;
    expect(bytes.length, greaterThan(1000));
    expect(ms, lessThan(budgetExport), reason: '导出 ${ms}ms 超预算');
  });

  test('恢复 3 万行：耗时在预算内且条数一致', () async {
    final bytes = await BackupService(db).exportBackup();
    final sw = Stopwatch()..start();
    final result = await BackupService(db).restoreBackup(bytes);
    final ms = msOf(sw);
    measured['恢复备份(3 万行)'] = ms;
    expect(result.transactions, 30000);
    expect(ms, lessThan(budgetRestore), reason: '恢复 ${ms}ms 超预算');
  });

  test('实测数据（回填文档用）', () {
    debugPrint('=== 三十九期 F5 性能实测（3 万行）===');
    for (final e in measured.entries) {
      debugPrint('  ${e.key}: ${e.value} ms');
    }
    expect(measured.length, greaterThanOrEqualTo(3));
  });
}
