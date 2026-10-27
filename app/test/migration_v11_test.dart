import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';

/// 二十九期 F8：`accounts.card_face_strip` 列 schema v11 迁移。
///
/// 预置 v10 结构的 accounts（含 card_face / card_face_opacity、无 card_face_strip）
/// + transactions，user_version=10，打开后验证：升级到 v11、**数据不丢**、
/// 旧账户 cardFaceStrip 为 null（默认底色）、重开幂等。
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('suiyin_mig_v11_');
    file = File('${dir.path}/mig.db');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> userVersion(AppDatabase db) async {
    final row = await db.customSelect('PRAGMA user_version').getSingle();
    return row.read<int>('user_version');
  }

  String accountsV10Ddl() => '''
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
  card_face BLOB,
  card_face_opacity INTEGER
);''';

  String transactionsV10Ddl() => '''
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

  void seedV10(dynamic raw) {
    final ts = DateTime.utc(2026, 9, 15, 12).millisecondsSinceEpoch ~/ 1000;
    raw.execute(accountsV10Ddl());
    raw.execute(transactionsV10Ddl());
    raw.execute(
        "INSERT INTO accounts (id, journal_id, name, type, initial_balance, balance, icon, active, note, card_face, card_face_opacity) VALUES (1, 1, '招商卡', 'savings', 100000, 99900, 'custom:card_savings', 1, '工资卡', X'01030507', 42);");
    raw.execute(
        "INSERT INTO transactions (id, journal_id, account_id, type, amount, datetime, created_at, updated_at) VALUES (7, 1, 1, 'expense', 100, $ts, $ts, $ts);");
    raw.execute('PRAGMA user_version = 10;');
  }

  test('v10 → v11：新增 card_face_strip 列，账户/流水/卡面数据不丢，user_version 升到 11',
      () async {
    final db = AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV10));

    final accounts = await db.select(db.accounts).get();
    expect(accounts, hasLength(1));
    expect(accounts.single.name, '招商卡');
    expect(accounts.single.balance, 99900);
    expect(accounts.single.cardFace, Uint8List.fromList([1, 3, 5, 7]));
    expect(accounts.single.cardFaceOpacity, 42, reason: 'F6 字段保留');
    expect(accounts.single.cardFaceStrip, isNull, reason: '旧账户无横条，默认底色');

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1));
    expect(txs.single.amount, 100);
    expect(txs.single.balanceAfter, 99900);

    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(db), db.schemaVersion);
    await db.close();
  });

  test('迁移幂等：已升级库重开不重复加列、数据完整', () async {
    final first =
        AppDatabase.forTestingWith(NativeDatabase(file, setup: seedV10));
    expect((await first.select(first.accounts).getSingle()).name, '招商卡');
    await first.close();

    final second = AppDatabase.forTestingWith(NativeDatabase(file));
    final row = await second.select(second.accounts).getSingle();
    expect(row.id, 1);
    expect(row.cardFaceStrip, isNull);
    // 三十七期 F1：schemaVersion 升到 12（只加索引）；这里断言"升级到当前版本"而不写死数字
    expect(await userVersion(second), second.schemaVersion);
    await second.close();
  });
}
