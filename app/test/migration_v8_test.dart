import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';

/// 二十五期 F2：Budgets.sort 列 schema v8 迁移。
///
/// 预置 v7 结构的 budgets 表（无 sort 列）+ 两行数据，user_version=7，
/// 打开 AppDatabase 后验证：自动升级到 v8、按 id 回填 sort、重开幂等。
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('suiyin_mig_v8_');
    file = File('${dir.path}/mig.db');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> userVersion(AppDatabase db) async {
    final row = await db.customSelect('PRAGMA user_version').getSingle();
    return row.read<int>('user_version');
  }

  /// v7 结构的最小 budgets 表 DDL（无 sort 列）；外加空 transactions 表，
  /// 供 beforeOpen 的余额回填查询（升级路径）正常执行。
  String budgetsV7Ddl() => '''
CREATE TABLE budgets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  journal_id INTEGER NOT NULL,
  category_id INTEGER,
  period TEXT NOT NULL,
  amount INTEGER NOT NULL,
  recurring INTEGER NOT NULL DEFAULT 1,
  end_date TEXT,
  period_start INTEGER NOT NULL
);''';

  String transactionsDdl() => '''
CREATE TABLE transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id INTEGER,
  balance_after INTEGER
);''';

  test('v7 → v8：新增 sort 列并按 id 回填，user_version 升到 8', () async {
    final db = AppDatabase.forTestingWith(NativeDatabase(file, setup: (raw) {
      raw.execute(budgetsV7Ddl());
      raw.execute(transactionsDdl());
      raw.execute(
          "INSERT INTO budgets (id, journal_id, category_id, period, amount, recurring, period_start) VALUES (7, 1, 100, 'month', 5000, 1, 0);");
      raw.execute(
          "INSERT INTO budgets (id, journal_id, category_id, period, amount, recurring, period_start) VALUES (3, 1, NULL, 'month', 9000, 1, 0);");
      raw.execute('PRAGMA user_version = 7;');
    }));

    final rows = await (db.select(db.budgets)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

    expect(rows.map((r) => r.id).toList(), [3, 7]);
    // 旧数据按 id 回填 sort，顺序不变。
    expect(rows.map((r) => r.sort).toList(), [3, 7]);
    expect(await userVersion(db), 8);

    await db.close();
  });

  test('迁移幂等：已升级库重开不重复执行迁移、数据完整', () async {
    // 第一次打开：执行 v7 → v8 迁移。
    final first = AppDatabase.forTestingWith(NativeDatabase(file, setup: (raw) {
      raw.execute(budgetsV7Ddl());
      raw.execute(transactionsDdl());
      raw.execute(
          "INSERT INTO budgets (id, journal_id, category_id, period, amount, recurring, period_start) VALUES (5, 1, 100, 'month', 5000, 1, 0);");
      raw.execute('PRAGMA user_version = 7;');
    }));
    expect((await first.select(first.budgets).getSingle()).sort, 5);
    await first.close();

    // 第二次打开：user_version 已是 8，迁移被 `from < 8` 守卫跳过，不报重复加列。
    final second = AppDatabase.forTestingWith(NativeDatabase(file));
    final row = await second.select(second.budgets).getSingle();
    expect(row.id, 5);
    expect(row.sort, 5);
    expect(await userVersion(second), 8);
    await second.close();
  });
}
