import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/balance_calculator.dart';
import '../../data/crypto_utils.dart';
import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../journals/journals_providers.dart';

class AccountBrief {
  const AccountBrief({
    required this.id,
    required this.journalId,
    required this.name,
    required this.type,
    required this.initialBalance,
    required this.balance,
    required this.icon,
    required this.color,
    required this.active,
    required this.note,
    this.cardFace,
    this.cardFaceOpacity,
    this.cardFaceStrip,
  });

  factory AccountBrief.fromAccount(Account account) => AccountBrief(
        id: account.id,
        journalId: account.journalId,
        name: account.name,
        type: account.type,
        initialBalance: account.initialBalance,
        balance: account.balance,
        icon: account.icon,
        color: account.color,
        active: account.active,
        note: account.note,
        cardFace: account.cardFace,
        cardFaceOpacity: account.cardFaceOpacity,
        cardFaceStrip: account.cardFaceStrip,
      );

  final int id;
  final int journalId;
  final String name;
  final String type;
  final int initialBalance;
  final int balance;
  final String icon;
  final String? color;
  final bool active;
  final String? note;

  /// 卡面图片字节（二十八期 F2）；null = 无卡面。
  final Uint8List? cardFace;

  /// 卡面遮罩不透明度 0–100（二十九期 F6）；null = 未设置（按亮度自动建议）。
  final int? cardFaceOpacity;

  /// 记一笔账户选择行的背景横条图（二十九期 F8/D12）；null = 用默认底色。
  final Uint8List? cardFaceStrip;
}

class AccountsController extends Notifier<List<AccountBrief>> {
  AppDatabase get _db => ref.read(databaseProvider);

  /// 当前账本 id（M1.5 由 JournalsController 维护）
  int? get _currentJournalId =>
      ref.read(journalsControllerProvider.notifier).currentJournalId;

  @override
  List<AccountBrief> build() => const [];

  Future<void> load() async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    final rows = await (_db.select(_db.accounts)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([(t) => OrderingTerm.desc(t.active), (t) => OrderingTerm.asc(t.id)]))
        .get();
    state = rows.map(AccountBrief.fromAccount).toList();
  }

  Future<Account> create({
    required int journalId,
    required String name,
    required String type,
    int initialBalance = 0,
    String icon = '💳',
    String? color,
    String? note,
    String? cardNo,
    Uint8List? cardFace,
    int? cardFaceOpacity,
    Uint8List? cardFaceStrip,
  }) async {
    final cardNoEnc = cardNo == null || cardNo.isEmpty
        ? null
        : CryptoUtils.encrypt(cardNo);
    final id = await _db.into(_db.accounts).insert(
          AccountsCompanion.insert(
            journalId: journalId,
            name: name,
            type: type,
            initialBalance: Value(initialBalance),
            balance: Value(initialBalance),
            icon: Value(icon),
            color: Value(color),
            note: Value(note),
            cardNoEnc: Value(cardNoEnc),
            cardFace: Value(cardFace),
            cardFaceOpacity: Value(cardFaceOpacity),
            cardFaceStrip: Value(cardFaceStrip),
            active: const Value(true),
          ),
        );
    await load();
    return (await (_db.select(_db.accounts)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  /// 卡号更新规则：传入 null/空 → 不改动密文；传入非空且与新明文不等 → 重新加密存储。
  /// initialBalance 更新规则：balance = 旧 balance + (新 initialBalance - 旧 initialBalance)，
  /// 即保持「流水差额」不变，仅平移初始余额（balance = initialBalance + 流水差额 恒成立）。
  Future<Account> update(
    int id, {
    String? name,
    String? type,
    int? initialBalance,
    String? icon,
    String? color,
    String? note,
    bool? active,
    String? cardNo,
    Uint8List? cardFace,
    int? cardFaceOpacity,
    Uint8List? cardFaceStrip,
    bool clearCardFace = false,
    bool writeCardFaceStrip = false,
  }) async {
    final account = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (account == null) {
      throw StateError('账户不存在');
    }
    String? cardNoEnc = account.cardNoEnc;
    if (cardNo != null && cardNo.isNotEmpty) {
      final curPlain = (account.cardNoEnc == null || account.cardNoEnc!.isEmpty)
          ? null
          : _tryDecrypt(account.cardNoEnc!);
      if (curPlain != cardNo) {
        cardNoEnc = CryptoUtils.encrypt(cardNo);
      }
    }

    int? newBalance;
    if (initialBalance != null && initialBalance != account.initialBalance) {
      newBalance =
          account.balance + (initialBalance - account.initialBalance);
    }

    await _db.transaction(() async {
      final companion = AccountsCompanion(
        name: name == null ? const Value.absent() : Value(name),
        type: type == null ? const Value.absent() : Value(type),
        initialBalance: initialBalance == null
            ? const Value.absent()
            : Value(initialBalance),
        balance: newBalance == null ? const Value.absent() : Value(newBalance),
        icon: icon == null ? const Value.absent() : Value(icon),
        color: color == null ? const Value.absent() : Value(color),
        note: note == null ? const Value.absent() : Value(note),
        active: active == null ? const Value.absent() : Value(active),
        cardNoEnc: cardNoEnc == null ? const Value.absent() : Value(cardNoEnc),
        // 卡面 / 遮罩 / 横条三个字段**各自独立**判定（三十期 F4 / D9=B）：
        // 本次改动涉及哪个字段就写哪个，其余一律 `Value.absent()`（不改动）；
        // 废掉旧的「cardFace 非空就连带写横条」耦合，避免只调遮罩时把横条清空。
        cardFace: clearCardFace
            ? const Value<Uint8List?>(null)
            : (cardFace == null
                ? const Value.absent()
                : Value<Uint8List?>(cardFace)),
        // 遮罩不透明度：传入非空才写（null = 不改动）。
        cardFaceOpacity: cardFaceOpacity == null
            ? const Value.absent()
            : Value<int?>(cardFaceOpacity),
        // 横条：显式声明本次要写才写（可为 null，用于「换新卡面但未裁横条」）；
        // clearCardFace 时一并清空。
        cardFaceStrip: clearCardFace
            ? const Value<Uint8List?>(null)
            : (writeCardFaceStrip
                ? Value<Uint8List?>(cardFaceStrip)
                : const Value.absent()),
      );
      await (_db.update(_db.accounts)..where((t) => t.id.equals(id)))
          .write(companion);
    });
await load();
    return (await (_db.select(_db.accounts)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<void> delete(int id) async {
    final account = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (account == null) {
      throw StateError('账户不存在');
    }
    final txCount = await (_db.selectOnly(_db.transactions)
          ..addColumns([_db.transactions.id.count()])
          ..where(_db.transactions.accountId.equals(id)))
        .map((row) => row.read(_db.transactions.id.count())!)
        .getSingle();
    if (txCount > 0) {
      throw StateError('账户存在流水，禁止删除');
    }
    await (_db.delete(_db.accounts)..where((t) => t.id.equals(id))).go();
    await load();
  }

  Future<void> toggleActive(int id) async {
    final account = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (account == null) {
      throw StateError('账户不存在');
    }
    await (_db.update(_db.accounts)..where((t) => t.id.equals(id)))
        .write(AccountsCompanion(active: Value(!account.active)));
    await load();
  }

  /// 统一更新余额：初值 + 流水差额（M1.6 第 1 步实现的公共函数，流水模块增删改后亦调用）。
  Future<int> recalcBalance(int accountId) =>
      recalcAccountBalances(_db, accountId);

  /// 脱敏展示卡号：cardNoEnc 空 → ''；否则解密后 maskCard。
  String displayCardNo(Account account) {
    if (account.cardNoEnc == null || account.cardNoEnc!.isEmpty) return '';
    return CryptoUtils.maskCard(CryptoUtils.decrypt(account.cardNoEnc!));
  }

  String? _tryDecrypt(String cipher) {
    try {
      return CryptoUtils.decrypt(cipher);
    } on FormatException {
      return null;
    }
  }
}