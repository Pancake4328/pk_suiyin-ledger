import 'package:drift/drift.dart';

import '../data/database.dart';

/// 流水搜索条件。全部可空 = 不过滤。
class SearchCriteria {
  const SearchCriteria({
    this.keyword,
    this.start,
    this.end,
    this.minAmount,
    this.maxAmount,
    this.accountId,
    this.journalId,
    this.categoryId,
    this.tagId,
    this.type,
  });

  final String? keyword;
  final DateTime? start;
  final DateTime? end;
  final int? minAmount;
  final int? maxAmount;
  final int? accountId;
  final int? journalId;
  final int? categoryId;
  final int? tagId;

  /// type：expense / income / adjust / transfer
  final String? type;
}

/// 搜索结果行（含展示所需联查字段）。
class SearchResultRow {
  const SearchResultRow({
    required this.id,
    required this.journalId,
    required this.accountId,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.datetime,
    required this.note,
    this.categoryName,
    this.tags = const [],
  });

  final int id;
  final int journalId;
  final int accountId;
  final String type;
  final int amount;
  final int? categoryId;
  final DateTime datetime;
  final String note;
  final String? categoryName;
  final List<String> tags;
}

/// 关键字：note 含 '%kw%' 或分类名含、或标签名含。
/// 时间/金额区间、账户/账本/分类/标签/类型精确过滤，结果按 datetime 倒序、再按 id 倒序。
class TransactionSearch {
  /// [limit] 默认 200 条上限，防止大结果集渲染卡顿；调用方可传入更大/更小值。
  static Future<List<SearchResultRow>> search(
    AppDatabase db,
    SearchCriteria c, {
    int limit = 200,
  }) async {
    final base = db.select(db.transactions).join([
      leftOuterJoin(
        db.categories,
        db.categories.id.equalsExp(db.transactions.categoryId),
      ),
      leftOuterJoin(
        db.txTags,
        db.txTags.txId.equalsExp(db.transactions.id),
      ),
      leftOuterJoin(db.tags, db.tags.id.equalsExp(db.txTags.tagId)),
    ]);

    final conditions = <Expression<bool>>[];

    final keyword = c.keyword?.trim();
    if (keyword != null && keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      conditions.add(
        db.transactions.note.like(pattern) |
            db.categories.name.like(pattern) |
            db.tags.name.like(pattern),
      );
    }
    if (c.start != null) {
      conditions.add(db.transactions.datetime.isBiggerOrEqualValue(c.start!));
    }
    if (c.end != null) {
      conditions.add(db.transactions.datetime.isSmallerOrEqualValue(c.end!));
    }
    if (c.minAmount != null) {
      conditions.add(db.transactions.amount.isBiggerOrEqualValue(c.minAmount!));
    }
    if (c.maxAmount != null) {
      conditions.add(db.transactions.amount.isSmallerOrEqualValue(c.maxAmount!));
    }
    if (c.accountId != null) {
      conditions.add(db.transactions.accountId.equals(c.accountId!));
    }
    if (c.journalId != null) {
      conditions.add(db.transactions.journalId.equals(c.journalId!));
    }
    if (c.categoryId != null) {
      conditions.add(db.transactions.categoryId.equals(c.categoryId!));
    }
    if (c.tagId != null) {
      conditions.add(db.tags.id.equals(c.tagId!));
    }
    if (c.type != null) {
      conditions.add(db.transactions.type.equals(c.type!));
    }

    if (conditions.isNotEmpty) {
      base.where(conditions.reduce((a, b) => a & b));
    }
    base.orderBy([
      OrderingTerm.desc(db.transactions.datetime),
      OrderingTerm.desc(db.transactions.id),
    ]);

    final rows = await base.get();

    final byId = <int, SearchResultRow>{};
    for (final joinRow in rows) {
      final tx = joinRow.readTable(db.transactions);
      final tagName = joinRow.readTableOrNull(db.tags)?.name;
      final existing = byId[tx.id];
      if (existing != null) {
        if (tagName != null && !existing.tags.contains(tagName)) {
          byId[tx.id] = SearchResultRow(
            id: existing.id,
            journalId: existing.journalId,
            accountId: existing.accountId,
            type: existing.type,
            amount: existing.amount,
            categoryId: existing.categoryId,
            datetime: existing.datetime,
            note: existing.note,
            categoryName: existing.categoryName,
            tags: [...existing.tags, tagName],
          );
        }
        continue;
      }
      byId[tx.id] = SearchResultRow(
        id: tx.id,
        journalId: tx.journalId,
        accountId: tx.accountId,
        type: tx.type,
        amount: tx.amount,
        categoryId: tx.categoryId,
        datetime: tx.datetime,
        note: tx.note,
        categoryName: joinRow.readTableOrNull(db.categories)?.name,
        tags: tagName == null ? const [] : [tagName],
      );
    }
    return byId.values.take(limit).toList();
  }
}