import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/data_revision.dart';
import '../accounts/accounts_providers.dart';
import '../journals/journals_providers.dart';

class TransactionBrief {
  const TransactionBrief({
    required this.id,
    required this.journalId,
    required this.accountId,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.datetime,
    required this.note,
    required this.recurrence,
    this.transferPairId,
    this.balanceAfter,
  });

  factory TransactionBrief.fromTransaction(Transaction tx) => TransactionBrief(
        id: tx.id,
        journalId: tx.journalId,
        accountId: tx.accountId,
        type: tx.type,
        amount: tx.amount,
        categoryId: tx.categoryId,
        datetime: tx.datetime,
        note: tx.note,
        transferPairId: tx.transferPairId,
        recurrence: tx.recurrence,
        balanceAfter: tx.balanceAfter,
      );

  final int id;
  final int journalId;
  final int accountId;
  final String type;
  final int amount;
  final int? categoryId;
  final DateTime datetime;
  final String note;
  final String? recurrence;
  final int? transferPairId;
  final int? balanceAfter;
}

/// 流水 CRUD。本任务仅实现 expense/income/adjust，转账（transfer）留待 M1.9。
class TransactionsController extends Notifier<List<TransactionBrief>> {
  static const int _maxAmount = 999999999;

  AppDatabase get _db => ref.read(databaseProvider);

  int? get _currentJournalId =>
      ref.read(journalsControllerProvider.notifier).currentJournalId;

  @override
  List<TransactionBrief> build() => const [];

  /// 当前账本流水按 datetime 倒序（搜索 M2.6 实现）；limit/offset 可选分页，不传即全量。
  /// 三十七期 F2：**首屏按需加载**。
  ///
  /// 只加载「最近 [limit] 条」∪「当月全部」（大账本下 30k 行不再一次性进内存）。
  /// 其它范围由各页面按需查库（见 [TxQueryService]）。
  Future<void> loadInitial({int limit = 300, DateTime? now}) async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    final at = now ?? DateTime.now();
    final monthStart = DateTime(at.year, at.month);
    final recent = await (_db.select(_db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.datetime),
            (t) => OrderingTerm.desc(t.id),
          ])
          ..limit(limit))
        .get();
    final thisMonth = await (_db.select(_db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..where((t) => t.datetime.isBiggerOrEqualValue(monthStart))
          ..orderBy([
            (t) => OrderingTerm.desc(t.datetime),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    final byId = <int, Transaction>{};
    for (final row in [...recent, ...thisMonth]) {
      byId[row.id] = row;
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        final byTime = b.datetime.compareTo(a.datetime);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    state = merged.map(TransactionBrief.fromTransaction).toList();
  }

  Future<void> load({int? limit, int? offset}) async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    final query = _db.select(_db.transactions)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.datetime),
            (t) => OrderingTerm.desc(t.id),
          ]);
    if (limit != null) {
      query.limit(limit, offset: offset ?? 0);
    }
    final rows = await query.get();
    state = rows.map(TransactionBrief.fromTransaction).toList();
  }

  Future<Transaction> add({
    required int journalId,
    required int accountId,
    required String type,
    required int amount,
    int? categoryId,
    required DateTime datetime,
    String note = '',
    List<int>? tagIds,
  }) async {
    _validateType(type);
    _validateAmount(type, amount);
    await _validateCategory(type, categoryId);

    Transaction? created;
    await _db.transaction(() async {
      if (type == 'expense') {
        await _ensureBalanceNonNegative(accountId, -amount);
      } else if (type == 'adjust') {
        await _ensureBalanceNonNegative(accountId, amount);
      }
      final now = DateTime.now();
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: accountId,
              type: type,
              amount: amount,
              categoryId: Value(categoryId),
              datetime: datetime,
              note: Value(note),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      if (tagIds != null && tagIds.isNotEmpty) {
        await _insertTxTags(id, tagIds);
      }
      await recalcAccountBalances(_db, accountId);
      created = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
    });
    await load();
    // 四十期 F1：写成功 → 广播数据变更（自缓存页据此重查）
    ref.read(dataRevisionProvider.notifier).bump();
    return created!;
  }

  Future<Transaction> update(
    int id, {
    int? accountId,
    String? type,
    int? amount,
    int? categoryId,
    DateTime? datetime,
    String? note,
    List<int>? tagIds,
  }) async {
    final tx = await (_db.select(_db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (tx == null) {
      throw StateError('流水不存在');
    }
    final newType = type ?? tx.type;
    final newAmount = amount ?? tx.amount;
    _validateType(newType);
    _validateAmount(newType, newAmount);
    final newCategoryId = categoryId ?? tx.categoryId;
    await _validateCategory(newType, newCategoryId);

    await _db.transaction(() async {
      await (_db.update(_db.transactions)..where((t) => t.id.equals(id)))
          .write(TransactionsCompanion(
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        type: type == null ? const Value.absent() : Value(type),
        amount: amount == null ? const Value.absent() : Value(amount),
        categoryId:
            categoryId == null ? const Value.absent() : Value(categoryId),
        datetime:
            datetime == null ? const Value.absent() : Value(datetime),
        note: note == null ? const Value.absent() : Value(note),
        updatedAt: Value(DateTime.now()),
        version: Value(tx.version + 1),
      ));
      if (tagIds != null) {
        await (_db.delete(_db.txTags)..where((t) => t.txId.equals(id))).go();
        await _insertTxTags(id, tagIds);
      }
      final newAccountId = accountId ?? tx.accountId;
      await recalcAccountBalances(_db, newAccountId);
      if (newAccountId != tx.accountId) {
        await recalcAccountBalances(_db, tx.accountId);
      }
    });
    await load();
    ref.read(dataRevisionProvider.notifier).bump(); // 四十期 F1
    return (await (_db.select(_db.transactions)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<void> delete(int id) async {
    final tx = await (_db.select(_db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (tx == null) {
      throw StateError('流水不存在');
    }
    await _db.transaction(() async {
      await (_db.delete(_db.txTags)..where((t) => t.txId.equals(id))).go();
      final pairId = tx.transferPairId;
      if (pairId != null) {
        final pair = await (_db.select(_db.transactions)
              ..where((t) => t.transferPairId.equals(pairId)))
            .get();
        final accountIds = <int>{for (final p in pair) p.accountId};
        await (_db.delete(_db.transactions)
              ..where((t) => t.transferPairId.equals(pairId)))
            .go();
        for (final aid in accountIds) {
          await recalcAccountBalances(_db, aid);
        }
      } else {
        await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
        await recalcAccountBalances(_db, tx.accountId);
      }
    });
    await load();
    await ref.read(accountsControllerProvider.notifier).load();
    ref.read(dataRevisionProvider.notifier).bump(); // 四十期 F1
  }

  /// 转账：成对流水（transfer_out 转出账户 -amount / transfer_in 转入账户 +amount），同一 transferPairId（=转出流水 id）。
  Future<void> transfer({
    required int journalId,
    required int fromAccountId,
    required int toAccountId,
    required int amount,
    required DateTime datetime,
    String note = '',
  }) async {
    if (fromAccountId == toAccountId) {
      throw StateError('转出与转入账户不能相同');
    }
    if (amount <= 0) {
      throw StateError('转账金额必须大于0');
    }
    await _ensureBalanceNonNegative(fromAccountId, -amount);
    if (amount.abs() > _maxAmount) {
      throw StateError('金额过大');
    }
    // 内置隐藏「转账」分类（type=transfer，UI 不显示）：懒创建并挂到转账流水
    final transferCategoryId = await _ensureTransferCategory(journalId);
    await _db.transaction(() async {
      final now = DateTime.now();
      final outId = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: fromAccountId,
              type: 'transfer_out',
              amount: amount,
              categoryId: Value(transferCategoryId),
              datetime: datetime,
              note: Value(note),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: toAccountId,
              type: 'transfer_in',
              amount: amount,
              categoryId: Value(transferCategoryId),
              datetime: datetime,
              note: Value(note),
              transferPairId: Value(outId),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ),
          );
      await (_db.update(_db.transactions)..where((t) => t.id.equals(outId)))
          .write(TransactionsCompanion(transferPairId: Value(outId)));
      await recalcAccountBalances(_db, fromAccountId);
      await recalcAccountBalances(_db, toAccountId);
    });
    await load();
    await ref.read(accountsControllerProvider.notifier).load();
    ref.read(dataRevisionProvider.notifier).bump(); // 四十期 F1
  }

  /// 确保账本存在内置「转账」分类（type=transfer，UI 隐藏，供转账流水挂靠）。
  Future<int> _ensureTransferCategory(int journalId) async {
    final existing = await (_db.select(_db.categories)
          ..where((t) =>
              t.journalId.equals(journalId) & t.type.equals('transfer')))
        .getSingleOrNull();
    if (existing != null) return existing.id;
    final id = await _db.into(_db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId,
          name: '转账',
          type: 'transfer',
          icon: const Value('🔄'),
        ));
    return id;
  }

  void _validateType(String type) {
    if (type != 'expense' &&
        type != 'income' &&
        type != 'adjust' &&
        type != 'transfer_out' &&
        type != 'transfer_in') {
      throw StateError('不支持的流水类型');
    }
  }

  /// expense/income 强制 >0；adjust 允许带符号（负数即调减），绝对值限 9 位分。
  void _validateAmount(String type, int amount) {
    if ((type == 'expense' ||
            type == 'income' ||
            type == 'transfer_out' ||
            type == 'transfer_in') &&
        amount <= 0) {
      throw StateError('金额必须大于0');
    }
    if (amount.abs() > _maxAmount) {
      throw StateError('金额过大');
    }
  }

  /// 账户余额不允许为负：delta 为负表示支出/转出，校验后余额 >=0。
  Future<void> _ensureBalanceNonNegative(int accountId, int delta) async {
    final account = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(accountId)))
        .getSingleOrNull();
    if (account == null) return;
    final newBalance = account.balance + delta;
    if (newBalance < 0) {
      throw StateError('余额不足：该操作将使账户「${account.name}」变为负数');
    }
  }

  /// 分类类型必须与流水类型匹配；adjust 可不带分类。
  Future<void> _validateCategory(String type, int? categoryId) async {
    if (type == 'adjust' || categoryId == null) {
      return;
    }
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(categoryId)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
    if (category.type != type) {
      throw StateError('分类与类型不匹配');
    }
  }

  Future<void> _insertTxTags(int txId, List<int> tagIds) async {
    for (final tagId in tagIds) {
      await _db.into(_db.txTags).insert(TxTagsCompanion.insert(
            txId: txId,
            tagId: tagId,
          ));
    }
  }
}