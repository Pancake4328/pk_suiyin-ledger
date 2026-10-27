import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';

/// 二十五期 F2：Budgets.sort 列 schema v8 迁移。
///
/// 预置 v7 结构的 budgets 表（无 sort 列）+ 两行数据，user_version=7，
/// 打开 AppDatabase 后验证：自动升级（当前 schema 为 v11）、按 id 回填 sort、重开幂等。
///
/// 注：二十八期 F2 把 schema 升到 v9（accounts.card_face）、二十九期 F6 升到 v10
/// （accounts.card_face_opacity）、F8 升到 v11（accounts.card_face_strip），
/// 故本用例的期望 user_version 同步为 11，并补 accounts 表以走通 v8→v11 加列迁移。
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

  /// v8 结构 accounts（无 card_face），供 v8→v9 加列迁移执行。
  String accountsV8Ddl() => '''
CREATE TABLE accounts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  journal_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  initial_balance INTEGER NOT NULL DEFAULT 0,
  balance INTEGER NOT NULL DEFAULT 0,
  icon TEXT NOT NULL DEFAULT '💳',
  color TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  note TEXT,
  card_no_enc TEXT
);''';

  test('v7 → 当前：新增 sort 列并按 id 回填，user_version 升到 11', () async {
    final db = AppDatabase.forTestingWith(NativeDatabase(file, setup: (raw) {
      raw.execute(budgetsV7Ddl());
      raw.execute(transactionsDdl());
      raw.execute(accountsV8Ddl());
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
    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(db), db.schemaVersion);

    await db.close();
  });

  test('迁移幂等：已升级库重开不重复执行迁移、数据完整', () async {
    // 第一次打开：执行 v7 → 当前迁移。
    final first = AppDatabase.forTestingWith(NativeDatabase(file, setup: (raw) {
      raw.execute(budgetsV7Ddl());
      raw.execute(transactionsDdl());
      raw.execute(accountsV8Ddl());
      raw.execute(
          "INSERT INTO budgets (id, journal_id, category_id, period, amount, recurring, period_start) VALUES (5, 1, 100, 'month', 5000, 1, 0);");
      raw.execute('PRAGMA user_version = 7;');
    }));
    expect((await first.select(first.budgets).getSingle()).sort, 5);
    await first.close();

    // 第二次打开：user_version 已是 11，迁移被 `from < 11` 守卫跳过，不报重复加列。
    final second = AppDatabase.forTestingWith(NativeDatabase(file));
    final row = await second.select(second.budgets).getSingle();
    expect(row.id, 5);
    expect(row.sort, 5);
    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(second), second.schemaVersion);
    await second.close();
  });
}
