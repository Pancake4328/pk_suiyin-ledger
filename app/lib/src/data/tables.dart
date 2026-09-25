import 'package:drift/drift.dart';

class Users extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get username => text().unique()();
  TextColumn get passwordEnc => text()();
  TextColumn get cloudId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

class Journals extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get ownerUserId => integer().references(Users, #id)();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('📒'))();
  TextColumn get color => text().nullable()();
  TextColumn get note => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get budgetEnabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
}

class JournalMembers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  IntColumn get userId => integer().references(Users, #id)();
  TextColumn get role => text().withDefault(const Constant('member'))();
}

class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  TextColumn get name => text()();
  TextColumn get type => text()();
  IntColumn get initialBalance => integer().withDefault(const Constant(0))();
  IntColumn get balance => integer().withDefault(const Constant(0))();
  TextColumn get icon => text().withDefault(const Constant('💳'))();
  TextColumn get color => text().nullable()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  TextColumn get note => text().nullable()();
  TextColumn get cardNoEnc => text().nullable()();

  /// 银行卡卡面（二十八期 F2）：裁剪后的图片字节（PNG）。null = 无卡面（默认样式）。
  BlobColumn get cardFace => blob().nullable()();

  /// 卡面可读性遮罩不透明度（二十九期 F6）：0–100（0 = 不叠遮罩、100 = 最浓）。
  /// null = 未设置（按卡面亮度自动给建议值，兼容旧数据）。
  IntColumn get cardFaceOpacity => integer().nullable()();

  /// 记一笔账户选择行的背景横条图（二十九期 F8/D12）：约 4:1 裁剪，独立于 cardFace。
  /// null = 未设置（行保持默认底色）。
  BlobColumn get cardFaceStrip => blob().nullable()();
}

class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  IntColumn get parentId => integer().nullable()();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('🏷️'))();
  IntColumn get sort => integer().withDefault(const Constant(0))();
  TextColumn get type => text()();
}

class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  TextColumn get color => text().nullable()();

  /// 排序值（升序展示；拖拽排序时按新顺序重排，二十一期 F3）。
  IntColumn get sort => integer().withDefault(const Constant(0))();
}

@TableIndex(name: 'idx_tx_journal_dt', columns: {#journalId, #datetime})
@TableIndex(name: 'idx_tx_category', columns: {#categoryId})
@TableIndex(name: 'idx_tx_account', columns: {#accountId})
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  IntColumn get accountId => integer().references(Accounts, #id)();
  TextColumn get type => text()();
  IntColumn get amount => integer()();
  IntColumn get categoryId => integer().nullable().references(Categories, #id)();
  DateTimeColumn get datetime => dateTime()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get transferPairId => integer().nullable()();
  TextColumn get recurrence => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get version => integer().withDefault(const Constant(1))();

  /// 该笔流水发生**之后**的账户余额（分）。二十期余额落库冗余列：
  /// 由余额维护入口（balance_calculator 的 recomputeRunningBalances）写入。
  /// 可空仅为兼容迁移期，业务上应有值（由 verifyRunningBalances 校验）。
  IntColumn get balanceAfter => integer().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [];
}

class TxTags extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get txId => integer().references(Transactions, #id)();
  IntColumn get tagId => integer().references(Tags, #id)();
}

class Attachments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get txId => integer().nullable().references(Transactions, #id)();
  TextColumn get filename => text()();
  TextColumn get mime => text()();
  TextColumn get localPath => text().nullable()();
  TextColumn get webBlobKey => text().nullable()();
  IntColumn get size => integer().withDefault(const Constant(0))();
  BlobColumn get data => blob().nullable()();
}

class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  IntColumn get categoryId => integer().nullable()();
  TextColumn get period => text()();
  IntColumn get amount => integer()();
  BoolColumn get recurring => boolean().withDefault(const Constant(true))();
  DateTimeColumn get endDate => dateTime().nullable()();
  DateTimeColumn get periodStart => dateTime()();

  /// 排序值（升序展示；拖拽排序时按新顺序重排，二十五期 F2）。
  /// 整体预算（[categoryId] 为空）固定显示在最前、不参与拖拽，其 sort 不参与展示顺序。
  IntColumn get sort => integer().withDefault(const Constant(0))();
}

class Goals extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get journalId => integer().references(Journals, #id)();
  TextColumn get name => text()();
  IntColumn get targetAmount => integer()();
  DateTimeColumn get deadline => dateTime().nullable()();
  TextColumn get icon => text().withDefault(const Constant('🎯'))();
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(Constant(DateTime.utc(1970)))();
}

/// 预算-分类 多对多关联（一条预算可覆盖多个分类，如 吃+住 共享额度）。
class BudgetCategories extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get budgetId =>
      integer().references(Budgets, #id, onDelete: KeyAction.cascade)();
  IntColumn get categoryId => integer().references(Categories, #id)();
}