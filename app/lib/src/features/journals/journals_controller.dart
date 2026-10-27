import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../auth/auth_providers.dart';

class JournalBrief {
  const JournalBrief({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.icon,
    required this.color,
    required this.note,
    required this.isDefault,
  });

  factory JournalBrief.fromJournal(Journal journal) => JournalBrief(
        id: journal.id,
        ownerUserId: journal.ownerUserId,
        name: journal.name,
        icon: journal.icon,
        color: journal.color,
        note: journal.note,
        isDefault: journal.isDefault,
      );

  final int id;
  final int ownerUserId;
  final String name;
  final String icon;
  final String? color;
  final String? note;
  final bool isDefault;
}

/// 首次登录自动建默认账本：该用户尚无任何账本时创建「默认账本」。
Future<void> ensureDefaultJournal(AppDatabase db, int userId) async {
  final count = await (db.selectOnly(db.journals)
        ..addColumns([db.journals.id.count()])
        ..where(db.journals.ownerUserId.equals(userId)))
      .map((row) => row.read(db.journals.id.count())!)
      .getSingle();
  if (count > 0) return;
  await db.into(db.journals).insert(JournalsCompanion.insert(
        ownerUserId: userId,
        name: '默认账本',
        isDefault: const Value(true),
        createdAt: DateTime.now(),
      ));
}

class JournalsController extends Notifier<List<JournalBrief>> {
  int? _currentJournalId;

  AppDatabase get _db => ref.read(databaseProvider);

  int? get _currentUserId => ref.read(authControllerProvider).currentUser?.id;

  @override
  List<JournalBrief> build() => const [];

  int? get currentJournalId => _currentJournalId;

  /// 切换当前账本。
  ///
  /// 三十六期 F3：除更新字段外**主动换一次 state 的 identity**，
  /// 让 `ref.listen`/`ref.watch` 的页面能感知"账本变了"并刷新
  /// （预算、账户、流水等数据在各入口已显式 reload；这里补齐"已打开页面"的感知）。
  void setCurrentJournal(int id) {
    _currentJournalId = id;
    state = [...state];
  }

  Future<void> load() async {
    final userId = _currentUserId;
    if (userId == null) {
      state = const [];
      _currentJournalId = null;
      return;
    }
    final rows = await (_db.select(_db.journals)
          ..where((t) => t.ownerUserId.equals(userId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.isDefault),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    state = rows.map(JournalBrief.fromJournal).toList();
    Journal? defaultJournal;
    for (final row in rows) {
      if (row.isDefault) {
        defaultJournal = row;
        break;
      }
    }
    defaultJournal ??= rows.isEmpty ? null : rows.first;
    _currentJournalId ??= defaultJournal?.id;
  }

  Future<Journal> create(
    String name, {
    String icon = '📒',
    String? color,
    String? note,
  }) async {
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('未登录，无法创建账本');
    }
    final count = await _countForUser(userId);
    final id = await _db.into(_db.journals).insert(JournalsCompanion.insert(
          ownerUserId: userId,
          name: name,
          icon: Value(icon),
          color: Value(color),
          note: Value(note),
          isDefault: Value(count == 0),
          createdAt: DateTime.now(),
        ));
    await load();
    return (await (_db.select(_db.journals)
          ..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<Journal> update(
    int id, {
    String? name,
    String? icon,
    String? color,
    String? note,
    bool? isDefault,
  }) async {
    final journal = await (_db.select(_db.journals)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (journal == null) {
      throw StateError('账本不存在');
    }
    final makeDefault = isDefault ?? journal.isDefault;
    await _db.transaction(() async {
      if (makeDefault) {
        await (_db.update(_db.journals)
              ..where((t) => t.ownerUserId.equals(journal.ownerUserId)))
            .write(const JournalsCompanion(isDefault: Value(false)));
      }
      await (_db.update(_db.journals)..where((t) => t.id.equals(id)))
          .write(JournalsCompanion(
        name: name == null ? const Value.absent() : Value(name),
        icon: icon == null ? const Value.absent() : Value(icon),
        color: color == null ? const Value.absent() : Value(color),
        note: note == null ? const Value.absent() : Value(note),
        isDefault: isDefault == null ? const Value.absent() : Value(isDefault),
      ));
    });
    await load();
    return (await (_db.select(_db.journals)
          ..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<void> delete(int id) async {
    final journal = await (_db.select(_db.journals)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (journal == null) {
      throw StateError('账本不存在');
    }
    final accountCount = await (_db.selectOnly(_db.accounts)
          ..addColumns([_db.accounts.id.count()])
          ..where(_db.accounts.journalId.equals(id)))
        .map((row) => row.read(_db.accounts.id.count())!)
        .getSingle();
    final txCount = await (_db.selectOnly(_db.transactions)
          ..addColumns([_db.transactions.id.count()])
          ..where(_db.transactions.journalId.equals(id)))
        .map((row) => row.read(_db.transactions.id.count())!)
        .getSingle();
    if (accountCount > 0 || txCount > 0) {
      throw StateError('账本非空，禁止删除');
    }
    await (_db.delete(_db.journals)..where((t) => t.id.equals(id))).go();
    if (_currentJournalId == id) {
      _currentJournalId = null;
    }
    await load();
  }

  Future<int> _countForUser(int userId) async {
    return (await (_db.selectOnly(_db.journals)
          ..addColumns([_db.journals.id.count()])
          ..where(_db.journals.ownerUserId.equals(userId)))
        .map((row) => row.read(_db.journals.id.count())!)
        .getSingle());
  }
}