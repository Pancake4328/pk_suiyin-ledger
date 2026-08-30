import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [
  Users, Journals, JournalMembers, Accounts, Categories, Tags,
  Transactions, TxTags, Attachments, Budgets, Goals,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting() : super(_testingConnection());

  // 仅测试用：内存库，每实例隔离
  static QueryExecutor _testingConnection() => NativeDatabase.memory();

  @override
  int get schemaVersion => 1;
}

QueryExecutor _openConnection() {
  // M1.2 完善：Web 用 drift_flutter 的 Web 数据库（IndexedDB/WASM），Android 用原生 SQLite 文件，
  // 由 drift_flutter 自动按平台选择后端。
  return driftDatabase(name: 'bookkeeping');
}