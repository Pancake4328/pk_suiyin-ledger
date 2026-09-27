import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/settings_screen.dart';
import 'package:suiyin_ledger/src/features/settings/stats_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十三期 F5：设置入口 + 统计信息页。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accA;
  late int accB;
  late int catFood;
  late int catMilkTea;
  late int catTransport;
  late int catSalary;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p33-f5', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accA = await db.into(db.accounts).insert(AccountsCompanion.insert(
        journalId: journalId, name: '现金', type: 'cash'));
    accB = await db.into(db.accounts).insert(AccountsCompanion.insert(
        journalId: journalId, name: '银行卡', type: 'savings'));
    catFood = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '餐饮', type: 'expense'));
    catMilkTea = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId,
        name: '奶茶',
        type: 'expense',
        parentId: Value(catFood)));
    catTransport = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '交通', type: 'expense'));
    catSalary = await db.into(db.categories).insert(CategoriesCompanion.insert(
        journalId: journalId, name: '工资', type: 'income'));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> insertTx(
      DateTime dt, String type, int amount, int? cat, int? acc) async {
    final now = DateTime.now();
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: acc ?? accA,
          type: type,
          amount: amount,
          categoryId: Value(cat),
          datetime: dt,
          createdAt: now,
          updatedAt: now,
          version: const Value(1),
        ));
  }

  Future<void> seed() async {
    await insertTx(DateTime(2026, 9, 5, 9), 'expense', 1000, catFood, accA);
    await insertTx(DateTime(2026, 9, 10, 9), 'expense', 2000, catMilkTea, accA);
    await insertTx(DateTime(2026, 8, 15, 9), 'expense', 3000, catTransport, accB);
    await insertTx(DateTime(2026, 5, 1, 9), 'income', 5000, catSalary, accA);
    await insertTx(DateTime(2026, 1, 1, 9), 'income', 7000, catSalary, accA);
    await insertTx(DateTime(2026, 9, 13, 9), 'adjust', 200, null, accA);
    await insertTx(DateTime(2025, 12, 31, 9), 'expense', 500, catTransport, accA);
  }

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: child,
        ),
      );

  testWidgets('统计信息页：总览/时间/分类/账户/收支 均显示', (tester) async {
    await seed();
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const StatsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('统计信息'), findsOneWidget);
    // 总览
    expect(find.text('总览'), findsOneWidget);
    expect(find.text('流水总数'), findsOneWidget);
    expect(find.text('周期规则'), findsOneWidget);
    expect(find.text('2025-12-31'), findsOneWidget, reason: '最早流水');
    expect(find.text('2026-09-13'), findsOneWidget, reason: '最晚流水');
    // 按时间区分
    expect(find.text('按时间区分'), findsOneWidget);
    expect(find.text('2026 年 9 月'), findsWidgets, reason: '本月标签 + 逐月列表');
    expect(find.text('2026 年 8 月'), findsWidgets, reason: '上月标签 + 逐月列表');
    expect(find.text('2026 年'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    // 逐月
    expect(find.text('逐月条数'), findsOneWidget);
    // 分类（一级汇总 + 子分类）
    expect(find.text('支出分类（按一级汇总）'), findsOneWidget);
    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('奶茶 1 条'), findsOneWidget, reason: '子分类条数');
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('收入分类（按一级汇总）'), findsOneWidget);
    expect(find.text('工资'), findsOneWidget);
    expect(find.text('未分类'), findsOneWidget);
    // 账户
    expect(find.text('各账户流水条数'), findsOneWidget);
    expect(find.text('现金'), findsOneWidget);
    expect(find.text('银行卡'), findsOneWidget);
    // 收支合计（金额格式沿用 formatFen）
    expect(find.text('收入 / 支出合计'), findsOneWidget);
    expect(find.text('¥120.00'), findsOneWidget);
    expect(find.text('¥65.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页含「统计信息」入口，点击进入统计页', (tester) async {
    await seed();
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const SettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('统计信息'), findsOneWidget);
    await tester.ensureVisible(find.text('统计信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('统计信息'));
    await tester.pumpAndSettle();

    expect(find.byType(StatsScreen), findsOneWidget);
    expect(find.text('流水总数'), findsOneWidget);
  });
}
