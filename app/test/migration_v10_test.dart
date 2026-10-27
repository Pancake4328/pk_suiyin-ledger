import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';

/// 二十九期 F6：`accounts.card_face_opacity` 列 schema v10 迁移。
///
/// 预置 v9 结构的 accounts（含 card_face、无 card_face_opacity）+ transactions，
/// user_version=9，打开 AppDatabase 后验证：升级到当前 schema、**账户与流水数据不丢**、
/// 旧账户 cardFaceOpacity 为 null（走自动建议值）、重开幂等。
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('suiyin_mig_v10_');
    file = File('${dir.path}/mig.db');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> userVersion(AppDatabase db) async {
    final row = await db.customSelect('PRAGMA user_version').getSingle();
    return row.read<int>('user_version');
  }

  String accountsV9Ddl() => '''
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
  card_no_enc TEXT,
  card_face BLOB
);''';

  String transactionsV9Ddl() => '''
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

  void seedV9(dynamic raw) {
    final ts = DateTime.utc(2026, 9, 10, 12).millisecondsSinceEpoch ~/ 1000;
    raw.execute(accountsV9Ddl());
    raw.execute(transactionsV9Ddl());
    raw.execute(
        "INSERT INTO accounts (id, journal_id, name, type, initial_balance, balance, icon, active, note, card_face) VALUES (1, 1, '储蓄卡A', 'savings', 100000, 99900, 'custom:card_savings', 1, '工资卡', X'01030507');");
    raw.execute(
        "INSERT INTO transactions (id, journal_id, account_id, type, amount, datetime, created_at, updated_at) VALUES (7, 1, 1, 'expense', 100, $ts, $ts, $ts);");
    raw.execute('PRAGMA user_version = 9;');
  }

  test('v9 → 当前：新增 card_face_opacity 列，账户/流水/卡面数据不丢，user_version 升到 11',
      () async {
    final db = AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV9));

    final accounts = await db.select(db.accounts).get();
    expect(accounts, hasLength(1));
    expect(accounts.single.name, '储蓄卡A');
    expect(accounts.single.balance, 99900);
    expect(accounts.single.cardFace, Uint8List.fromList([1, 3, 5, 7]),
        reason: '旧卡面字节保留');
    expect(accounts.single.cardFaceOpacity, isNull,
        reason: '旧账户未设遮罩不透明度，走自动建议值');

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1));
    expect(txs.single.amount, 100);
    expect(txs.single.balanceAfter, 99900, reason: '升级路径余额回填照常执行');

    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(db), db.schemaVersion);
    await db.close();
  });

  test('迁移幂等：已升级库重开不重复加列、数据完整', () async {
    final first = AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV9));
    expect((await first.select(first.accounts).getSingle()).name, '储蓄卡A');
    await first.close();

    final second = AppDatabase.forTestingWith(NativeDatabase(file));
    final row = await second.select(second.accounts).getSingle();
    expect(row.id, 1);
    expect(row.cardFaceOpacity, isNull);
    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(second), second.schemaVersion);
    await second.close();
  });
}
