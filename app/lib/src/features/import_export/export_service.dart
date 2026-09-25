import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';

const Map<String, String> _typeNames = {
  'expense': '支出',
  'income': '收入',
  'adjust': '调账',
  'transfer': '转账',
  'transfer_out': '转账',
  'transfer_in': '转账',
};

class _ExportRow {
  const _ExportRow({
    required this.tx,
    required this.journalName,
    required this.accountName,
    this.categoryName,
  });

  final Transaction tx;
  final String journalName;
  final String accountName;
  final String? categoryName;
}

/// 导出服务：CSV（UTF-8 带 BOM，Excel 中文兼容）与 JSON（完整数据）。
class ExportService {
  ExportService(this.db);

  final AppDatabase db;

  /// 导出 CSV。journalId 为空时导出全部账本流水。
  Future<String> exportCsv({int? journalId}) async {
    final rows = await _loadExportRows(journalId);
    final txIds = [for (final row in rows) row.tx.id];
    final tagsByTx = await _loadTagsByTx(txIds);
    final attachmentsByTx = await _loadAttachmentsByTx(txIds);

    final data = <List<String>>[
      const ['账本', '账户', '类型', '分类', '标签', '金额(元)', '日期', '备注', '附件'],
    ];
    for (final row in rows) {
      final tx = row.tx;
      final isTransfer = tx.type == 'transfer' ||
          tx.type == 'transfer_out' ||
          tx.type == 'transfer_in';
      final yuan = (isTransfer ? tx.amount.abs() : tx.amount) / 100;
      data.add([
        row.journalName,
        row.accountName,
        _typeNames[tx.type] ?? tx.type,
        row.categoryName ?? '',
        tagsByTx[tx.id] ?? '',
        yuan.toStringAsFixed(2),
        DateFormat('yyyy-MM-dd HH:mm').format(tx.datetime),
        tx.note,
        attachmentsByTx[tx.id] ?? '',
      ]);
    }
    final csv = Csv().encode(data);
    return '\uFEFF$csv';
  }

  /// 导出 JSON 完整数据。journalId 非空时仅包含该账本相关数据。
  Future<String> exportJson({int? journalId}) async {
    final users = await db.select(db.users).get();
    final journals = journalId == null
        ? await db.select(db.journals).get()
        : await (db.select(db.journals)
                  ..where((t) => t.id.equals(journalId)))
              .get();
    final accounts = journalId == null
        ? await db.select(db.accounts).get()
        : await (db.select(db.accounts)
                  ..where((t) => t.journalId.equals(journalId)))
              .get();
    final categories = journalId == null
        ? await db.select(db.categories).get()
        : await (db.select(db.categories)
                  ..where((t) => t.journalId.equals(journalId)))
              .get();
    final transactions = journalId == null
        ? await db.select(db.transactions).get()
        : await (db.select(db.transactions)
                  ..where((t) => t.journalId.equals(journalId)))
              .get();
    final txIds = [for (final t in transactions) t.id];
    final txTags = journalId == null
        ? await db.select(db.txTags).get()
        : txIds.isEmpty
            ? <TxTag>[]
            : await (db.select(db.txTags)
                      ..where((t) => t.txId.isIn(txIds)))
                  .get();
    final tagIds = {for (final t in txTags) t.tagId}.toList();
    final tags = journalId == null
        ? await db.select(db.tags).get()
        : tagIds.isEmpty
            ? <Tag>[]
            : await (db.select(db.tags)
                      ..where((t) => t.id.isIn(tagIds)))
                  .get();
    final attachments = journalId == null
        ? await db.select(db.attachments).get()
        : txIds.isEmpty
            ? <Attachment>[]
            : await (db.select(db.attachments)
                      ..where((t) => t.txId.isIn(txIds)))
                  .get();
    final budgets = journalId == null
        ? await db.select(db.budgets).get()
        : await (db.select(db.budgets)
                  ..where((t) => t.journalId.equals(journalId)))
              .get();
    final goals = journalId == null
        ? await db.select(db.goals).get()
        : await (db.select(db.goals)
                  ..where((t) => t.journalId.equals(journalId)))
              .get();

    return jsonEncode({
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'data': {
        'users': [for (final u in users) _userToJson(u)],
        'journals': [for (final j in journals) _journalToJson(j)],
        'accounts': [for (final a in accounts) _accountToJson(a)],
        'categories': [for (final c in categories) _categoryToJson(c)],
        'tags': [for (final t in tags) _tagToJson(t)],
        'transactions': [for (final t in transactions) _transactionToJson(t)],
        'txTags': [for (final t in txTags) _txTagToJson(t)],
        'attachments': [
          for (final a in attachments) _attachmentToJson(a),
        ],
        'budgets': [for (final b in budgets) _budgetToJson(b)],
        'goals': [for (final g in goals) _goalToJson(g)],
      },
    });
  }

  Future<List<_ExportRow>> _loadExportRows(int? journalId) async {
    final query = db.select(db.transactions).join([
      innerJoin(
        db.accounts,
        db.accounts.id.equalsExp(db.transactions.accountId),
      ),
      leftOuterJoin(
        db.categories,
        db.categories.id.equalsExp(db.transactions.categoryId),
      ),
      innerJoin(
        db.journals,
        db.journals.id.equalsExp(db.transactions.journalId),
      ),
    ]);
    if (journalId != null) {
      query.where(db.transactions.journalId.equals(journalId));
    }
    query.orderBy([
      OrderingTerm.desc(db.transactions.datetime),
      OrderingTerm.desc(db.transactions.id),
    ]);
    final joinRows = await query.get();
    return [
      for (final joinRow in joinRows)
        _ExportRow(
          tx: joinRow.readTable(db.transactions),
          journalName: joinRow.readTable(db.journals).name,
          accountName: joinRow.readTable(db.accounts).name,
          categoryName: joinRow.readTableOrNull(db.categories)?.name,
        ),
    ];
  }

  Future<Map<int, String>> _loadTagsByTx(List<int> txIds) async {
    if (txIds.isEmpty) return {};
    final txTags = await (db.select(db.txTags)
          ..where((t) => t.txId.isIn(txIds)))
        .get();
    final tagIds = {for (final t in txTags) t.tagId}.toList();
    if (tagIds.isEmpty) return {};
    final tags = await (db.select(db.tags)
          ..where((t) => t.id.isIn(tagIds)))
        .get();
    final nameById = {for (final tag in tags) tag.id: tag.name};
    final result = <int, String>{};
    for (final txTag in txTags) {
      final name = nameById[txTag.tagId];
      if (name == null || name.isEmpty) continue;
      final existing = result[txTag.txId] ?? '';
      result[txTag.txId] =
          existing.isEmpty ? name : '$existing|$name';
    }
    return result;
  }

  Future<Map<int, String>> _loadAttachmentsByTx(List<int> txIds) async {
    if (txIds.isEmpty) return {};
    final rows = await (db.select(db.attachments)
          ..where((t) => t.txId.isIn(txIds)))
        .get();
    final result = <int, String>{};
    for (final row in rows) {
      final txId = row.txId;
      if (txId == null) continue;
      final existing = result[txId] ?? '';
      result[txId] =
          existing.isEmpty ? row.filename : '$existing;${row.filename}';
    }
    return result;
  }

  Map<String, dynamic> _userToJson(User u) => {
        'id': u.id,
        'username': u.username,
        'passwordEnc': u.passwordEnc,
        'cloudId': u.cloudId,
        'createdAt': u.createdAt.toIso8601String(),
      };

  Map<String, dynamic> _journalToJson(Journal j) => {
        'id': j.id,
        'ownerUserId': j.ownerUserId,
        'name': j.name,
        'icon': j.icon,
        'color': j.color,
        'note': j.note,
        'isDefault': j.isDefault,
        'budgetEnabled': j.budgetEnabled,
        'createdAt': j.createdAt.toIso8601String(),
      };

  Map<String, dynamic> _accountToJson(Account a) => {
        'id': a.id,
        'journalId': a.journalId,
        'name': a.name,
        'type': a.type,
        'initialBalance': a.initialBalance,
        'balance': a.balance,
        'icon': a.icon,
        'color': a.color,
        'active': a.active,
        'note': a.note,
        'cardNoEnc': a.cardNoEnc,
        // 二十八期 F2：卡面图片以 base64 随备份走（null = 无卡面）。
        'cardFace': a.cardFace == null ? null : base64Encode(a.cardFace!),
        // 二十九期 F6：卡面遮罩不透明度随备份走（null = 未设置）。
        'cardFaceOpacity': a.cardFaceOpacity,
        // 二十九期 F8：列表行背景横条图随备份走（null = 默认底色）。
        'cardFaceStrip':
            a.cardFaceStrip == null ? null : base64Encode(a.cardFaceStrip!),
      };

  Map<String, dynamic> _categoryToJson(Category c) => {
        'id': c.id,
        'journalId': c.journalId,
        'parentId': c.parentId,
        'name': c.name,
        'icon': c.icon,
        'sort': c.sort,
        'type': c.type,
      };

  Map<String, dynamic> _tagToJson(Tag t) => {
        'id': t.id,
        'name': t.name,
        'color': t.color,
      };

  Map<String, dynamic> _transactionToJson(Transaction t) => {
        'id': t.id,
        'journalId': t.journalId,
        'accountId': t.accountId,
        'type': t.type,
        'amount': t.amount,
        'categoryId': t.categoryId,
        'datetime': t.datetime.toIso8601String(),
        'note': t.note,
        'transferPairId': t.transferPairId,
        'recurrence': t.recurrence,
        'createdAt': t.createdAt.toIso8601String(),
        'updatedAt': t.updatedAt.toIso8601String(),
        'version': t.version,
      };

  Map<String, dynamic> _txTagToJson(TxTag t) => {
        'id': t.id,
        'txId': t.txId,
        'tagId': t.tagId,
      };

  Map<String, dynamic> _attachmentToJson(Attachment a) => {
        'id': a.id,
        'txId': a.txId,
        'filename': a.filename,
        'mime': a.mime,
        'localPath': a.localPath,
        'webBlobKey': a.webBlobKey,
        'size': a.size,
      };

  Map<String, dynamic> _budgetToJson(Budget b) => {
        'id': b.id,
        'journalId': b.journalId,
        'categoryId': b.categoryId,
        'period': b.period,
        'amount': b.amount,
        'periodStart': b.periodStart.toIso8601String(),
      };

  Map<String, dynamic> _goalToJson(Goal g) => {
        'id': g.id,
        'journalId': g.journalId,
        'name': g.name,
        'targetAmount': g.targetAmount,
        'deadline': g.deadline?.toIso8601String(),
        'icon': g.icon,
        'accountId': g.accountId,
      };
}