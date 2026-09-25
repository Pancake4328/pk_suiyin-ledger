import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'testing_connection_io.dart'
    if (dart.library.html) 'testing_connection_stub.dart';
import 'balance_calculator.dart';
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [
  Users, Journals, JournalMembers, Accounts, Categories, Tags,
  Transactions, TxTags, Attachments, Budgets, BudgetCategories, Goals,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting() : super(testingConnection());

  /// 测试专用：注入自定义执行器（如迁移测试中预置旧 schema 的内存库）。
  AppDatabase.forTestingWith(super.executor);

  @override
  int get schemaVersion => 11;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (migrator, from, to) async {
          if (from < 2) {
            // M3.7：attachments 新增可空 data 列（Web 端图片字节存 IndexedDB）；
            // 旧的 tx_id 为 NOT NULL，先存附件后关联需要可空，因此重建该表
            // （旧版本无任何附件数据，无实际数据损失）。
            await migrator.database.customStatement(
                'ALTER TABLE attachments RENAME TO attachments_old');
            await migrator.database.customStatement('''
CREATE TABLE attachments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tx_id INTEGER REFERENCES transactions (id),
  filename TEXT NOT NULL,
  mime TEXT NOT NULL,
  local_path TEXT,
  web_blob_key TEXT,
  size INTEGER NOT NULL DEFAULT 0,
  data BLOB
)''');
            await migrator.database.customStatement('''
INSERT INTO attachments (id, tx_id, filename, mime, local_path, web_blob_key, size)
SELECT id, tx_id, filename, mime, local_path, web_blob_key, size
FROM attachments_old''');
            await migrator.database
                .customStatement('DROP TABLE attachments_old');
          }
          if (from < 3) {
            await migrator.database.customStatement(
                "ALTER TABLE goals ADD COLUMN created_at TEXT NOT NULL DEFAULT '1970-01-01T00:00:00.000';");
          }
          if (from < 5) {
            await migrator.database.customStatement(
                "ALTER TABLE budgets ADD COLUMN recurring INTEGER NOT NULL DEFAULT 1;");
            await migrator.database.customStatement(
                "ALTER TABLE budgets ADD COLUMN end_date TEXT;");
            await migrator.createTable(budgetCategories);
          }
          if (from < 6) {
            // 二十期：流水表新增「该笔发生后的余额」冗余列；
            // 数据回填在 beforeOpen 中执行（见 backfillRunningBalances）。
            await migrator.database.customStatement(
                'ALTER TABLE transactions ADD COLUMN balance_after INTEGER;');
          }
          if (from < 7) {
            // 二十一期 F3：标签新增排序列；先按既有 id 顺序回填，保证升级后顺序不变
            await migrator.database.customStatement(
                'ALTER TABLE tags ADD COLUMN sort INTEGER NOT NULL DEFAULT 0;');
            await migrator.database
                .customStatement('UPDATE tags SET sort = id;');
          }
          if (from < 8) {
            // 二十五期 F2：预算新增排序列；先按既有 id 顺序回填，保证升级后顺序不变
            await migrator.database.customStatement(
                'ALTER TABLE budgets ADD COLUMN sort INTEGER NOT NULL DEFAULT 0;');
            await migrator.database
                .customStatement('UPDATE budgets SET sort = id;');
          }
          if (from < 9) {
            // 二十八期 F2：账户新增卡面图片列（可空 BLOB，旧账户保持默认样式）。
            await migrator.database.customStatement(
                'ALTER TABLE accounts ADD COLUMN card_face BLOB;');
          }
          if (from < 10) {
            // 二十九期 F6：账户新增卡面遮罩不透明度（可空 INTEGER，null = 自动建议值）。
            await migrator.database.customStatement(
                'ALTER TABLE accounts ADD COLUMN card_face_opacity INTEGER;');
          }
          if (from < 11) {
            // 二十九期 F8：账户新增「列表行背景横条」图（可空 BLOB，null = 默认底色）。
            await migrator.database.customStatement(
                'ALTER TABLE accounts ADD COLUMN card_face_strip BLOB;');
          }
        },
        beforeOpen: (details) async {
          // 二十期：余额落库。仅在本次是「升级打开」时回填一次
          // （幂等：recomputeRunningBalances 只写与期望值不同的行）。
          if (details.hadUpgrade) {
            await backfillRunningBalances(this);
          }
        },
      );
}

QueryExecutor _openConnection() {
  // M1.2 完善：Web 用 drift_flutter 的 Web 数据库（IndexedDB/WASM），Android 用原生 SQLite 文件，
  // 由 drift_flutter 自动按平台选择后端。
  return driftDatabase(name: 'bookkeeping');
}