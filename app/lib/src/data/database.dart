import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [
  Users, Journals, JournalMembers, Accounts, Categories, Tags,
  Transactions, TxTags, Attachments, Budgets, Goals,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;
}

QueryExecutor _openConnection() {
  // M1.2 完善：Web 用 drift_flutter 的 Web 数据库，Android 用原生 SQLite
  return NativeDatabase.memory(); // 占位实现，M1.2 替换
}