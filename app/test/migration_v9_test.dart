import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';

/// 二十八期 F2：`accounts.card_face` 列 schema v9 迁移。
///
/// 预置 v8 结构的 accounts（无 card_face）+ transactions（balance_after 可空），
/// user_version=8，打开 AppDatabase 后验证：升级到当前 schema（v11）、
/// **账户与流水数据不丢**、旧账户 cardFace 为 null、重开幂等。
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('suiyin_mig_v9_');
    file = File('${dir.path}/mig.db');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> userVersion(AppDatabase db) async {
    final row = await db.customSelect('PRAGMA user_version').getSingle();
    return row.read<int>('user_version');
  }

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

  String transactionsV8Ddl() => '''
CREATE TABLE transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  journal_id INTEGER NOT NULL,
  account_id INTEGER NOT NULL,
  type TEXT NOT NULL,
  amount INTEGER NOT NULL,
  category_id INTEGER,
  datetime TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  transfer_pair_id INTEGER,
  recurrence TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  balance_after INTEGER
);''';

  void seedV8(dynamic raw) {
    // drift 默认把 DateTime 存为 INTEGER（unix 秒）。
    final ts = DateTime.utc(2026, 8, 15, 12).millisecondsSinceEpoch ~/ 1000;
    raw.execute(accountsV8Ddl());
    raw.execute(transactionsV8Ddl());
    raw.execute(
        "INSERT INTO accounts (id, journal_id, name, type, initial_balance, balance, icon, active, note) VALUES (1, 1, '储蓄卡A', 'savings', 100000, 99900, 'custom:card_savings', 1, '工资卡');");
    raw.execute(
        "INSERT INTO transactions (id, journal_id, account_id, type, amount, datetime, created_at, updated_at) VALUES (7, 1, 1, 'expense', 100, $ts, $ts, $ts);");
    raw.execute('PRAGMA user_version = 8;');
  }

  test('v8 → 当前：新增 card_face 列，账户与流水数据不丢，user_version 升到 11', () async {
    final db = AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV8));

    final accounts = await db.select(db.accounts).get();
    expect(accounts, hasLength(1));
    expect(accounts.single.name, '储蓄卡A');
    expect(accounts.single.balance, 99900);
    expect(accounts.single.note, '工资卡');
    expect(accounts.single.cardFace, isNull, reason: '旧账户无卡面，默认样式');

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1));
    expect(txs.single.amount, 100);
    expect(txs.single.balanceAfter, 99900, reason: '升级路径余额回填照常执行');

    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(db), db.schemaVersion);
    await db.close();
  });

  test('迁移幂等：已升级库重开不重复加列、数据完整', () async {
    final first = AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV8));
    expect((await first.select(first.accounts).getSingle()).name, '储蓄卡A');
    await first.close();

    final second = AppDatabase.forTestingWith(NativeDatabase(file));
    final row = await second.select(second.accounts).getSingle();
    expect(row.id, 1);
    expect(row.cardFace, isNull);
    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(second), second.schemaVersion);
    await second.close();
  });
}
