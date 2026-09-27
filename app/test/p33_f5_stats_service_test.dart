import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/settings/stats_service.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 统计进入页面时实际执行的 SELECT 与返回行数。
class _SqlProbe extends QueryInterceptor {
  final List<String> statements = [];
  final List<int> rowCounts = [];
  int get totalRows => rowCounts.fold(0, (a, b) => a + b);
  void reset() {
    statements.clear();
    rowCounts.clear();
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    statements.add(statement);
    rowCounts.add(rows.length);
    return rows;
  }
}

/// 三十三期 F5：统计信息聚合层（只聚合、不读明细）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late int journalId;
  late int accountA;
  late int accountB;
  late int catFood; // 一级「餐饮」
  late int catMilkTea; // 子「奶茶」
  late int catTransport; // 一级「交通」（支出）
  late int catSalary; // 一级「工资」（收入）
  late int catTransfer; // 隐藏「转账」

  final now = DateTime(2026, 9, 20, 12);

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    journalId = await db.into(db.journals).insert(JournalsCompanion.insert(
          ownerUserId: 1,
          name: '测试账本',
          createdAt: DateTime.now(),
        ));
    accountA = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '现金',
          type: 'cash',
        ));
    accountB = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId,
          name: '银行卡',
          type: 'savings',
        ));
    catFood = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId, name: '餐饮', type: 'expense'));
    catMilkTea = await db
        .into(db.categories)
        .insert(CategoriesCompanion.insert(
          journalId: journalId, name: '奶茶', type: 'expense',
          parentId: Value(catFood),
        ));
    catTransport = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId, name: '交通', type: 'expense'));
    catSalary = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId, name: '工资', type: 'income'));
    catTransfer = await db.into(db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId, name: '转账', type: 'transfer'));
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertTx({
    required DateTime datetime,
    required String type,
    required int amount,
    int? categoryId,
    int? accountId,
    Recurrence? rec,
  }) async {
    final created = DateTime.now();
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId ?? accountA,
          type: type,
          amount: amount,
          categoryId: Value(categoryId),
          datetime: datetime,
          recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
          createdAt: created,
          updatedAt: created,
          version: const Value(1),
        ));
  }

  Future<void> seed() async {
    await insertTx(
        datetime: DateTime(2026, 9, 5, 9),
        type: 'expense',
        amount: 1000,
        categoryId: catFood);
    await insertTx(
        datetime: DateTime(2026, 9, 10, 9),
        type: 'expense',
        amount: 2000,
        categoryId: catMilkTea);
    await insertTx(
        datetime: DateTime(2026, 8, 15, 9),
        type: 'expense',
        amount: 3000,
        categoryId: catTransport,
        accountId: accountB);
    await insertTx(
        datetime: DateTime(2026, 5, 1, 9),
        type: 'income',
        amount: 5000,
        categoryId: catSalary);
    await insertTx(
        datetime: DateTime(2026, 1, 1, 9),
        type: 'income',
        amount: 7000,
        categoryId: catSalary);
    await insertTx(
        datetime: DateTime(2026, 9, 12, 9),
        type: 'transfer_out',
        amount: 1500,
        categoryId: catTransfer);
    await insertTx(datetime: DateTime(2026, 9, 13, 9), type: 'adjust', amount: 200);
    await insertTx(
        datetime: DateTime(2025, 12, 31, 9),
        type: 'expense',
        amount: 500,
        categoryId: catTransport);
  }

  test('各计数/时间维度/分类聚合与真实库一致', () async {
    await seed();
    // 一条周期源规则。
    await insertTx(
        datetime: DateTime(2026, 9, 1, 8),
        type: 'expense',
        amount: 999,
        categoryId: catFood,
        rec: const Recurrence(freq: 'monthly', day: 1));

    final s = await StatsService(db).load(journalId: journalId, now: now);

    // 总览
    expect(s.totalCount, 9);
    expect(s.earliest, DateTime(2025, 12, 31, 9));
    expect(s.latest, DateTime(2026, 9, 13, 9));

    // 时间维度（自然月/自然年）
    expect(s.thisMonthLabel, '2026 年 9 月');
    expect(s.lastMonthLabel, '2026 年 8 月');
    expect(s.thisYearLabel, '2026 年');
    expect(s.thisMonthCount, 5, reason: '9 月：09-05/09-10/09-12/09-13/09-01');
    expect(s.lastMonthCount, 1);
    expect(s.thisYearCount, 8, reason: '2026 年全部；仅 2025-12-31 不在本年');

    // 逐月条数（倒序）
    expect(s.monthly.map((m) => '${m.month}:${m.count}').toList(), [
      '2026-09:5',
      '2026-08:1',
      '2026-05:1',
      '2026-01:1',
      '2025-12:1',
    ]);

    // 分类：一级汇总 + 子分类
    final food = s.expenseGroups.firstWhere((g) => g.name == '餐饮');
    expect(food.count, 3, reason: '餐饮自身(09-05+09-01) + 奶茶(09-10)');
    expect(food.children.single.name, '奶茶');
    expect(food.children.single.count, 1);
    final transport = s.expenseGroups.firstWhere((g) => g.name == '交通');
    expect(transport.count, 2);
    expect(transport.children, isEmpty);
    final salary = s.incomeGroups.single;
    expect(salary.name, '工资');
    expect(salary.count, 2);

    // 未分类（adjust 无分类）
    expect(s.uncategorizedCount, 1);

    // 账户条数
    expect(s.accounts.firstWhere((a) => a.name == '现金').count, 8);
    expect(s.accounts.firstWhere((a) => a.name == '银行卡').count, 1);

    // 收支合计
    expect(s.incomeCount, 2);
    expect(s.incomeTotal, 12000);
    expect(s.expenseCount, 5, reason: '支出 09-05/09-10/08-15/2025-12-31/09-01');
    expect(s.expenseTotal, 7499);

    // 周期规则条数（只算源规则）
    expect(s.ruleCount, 1);
  });

  test('大数据量：load 只做聚合，读入内存行数远小于流水数', () async {
    // 换用可观测执行器。
    await db.close();
    final probe = _SqlProbe();
    db = AppDatabase.forTestingWith(
      NativeDatabase.memory().interceptWith(probe),
    );
    final localJournal = await db.into(db.journals).insert(
        JournalsCompanion.insert(
            ownerUserId: 1, name: 'j', createdAt: DateTime.now()));
    final acc = await db.into(db.accounts).insert(AccountsCompanion.insert(
        journalId: localJournal, name: 'a', type: 'cash'));
    final cat = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: localJournal, name: 'c', type: 'expense'));
    final created = DateTime.now();
    await db.transaction(() async {
      for (var i = 0; i < 500; i++) {
        await db.into(db.transactions).insert(TransactionsCompanion.insert(
              journalId: localJournal,
              accountId: acc,
              type: 'expense',
              amount: 100 + i,
              categoryId: Value(cat),
              datetime: DateTime(2026, 1, 1).add(Duration(days: i)),
              createdAt: created,
              updatedAt: created,
              version: const Value(1),
            ));
      }
    });

    probe.reset();
    final s = await StatsService(db).load(
        journalId: localJournal, now: DateTime(2026, 6, 1));
    expect(s.totalCount, 500);
    expect(probe.totalRows, lessThan(50),
        reason: '聚合只返回少量汇总行；实际=${probe.totalRows}');
    expect(
      probe.statements.where((st) => st.trim() == 'SELECT * FROM "transactions"'),
      isEmpty,
      reason: '不得整表读取流水明细',
    );
  });
}
