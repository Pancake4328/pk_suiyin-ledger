import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drift/drift.dart' show Value;
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/reports/trend_chart.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('trend-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(journalId: journalId, name: '现金', type: 'cash');
    accountId = account.id;
  }

  Future<void> insertTx(String type, int amount, DateTime datetime) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          journalId: journalId,
          accountId: accountId,
          type: type,
          amount: amount,
          categoryId: const Value.absent(),
          datetime: datetime,
          createdAt: datetime,
          updatedAt: datetime,
        ));
  }

  // 场景数据：当前账本 2026-08-10 一笔支出 3000 分 = 30 元。
  Future<void> seed() async {
    await insertTx('expense', 3000, DateTime(2026, 8, 10, 12));
  }

  DateTime lastDayOfMonth(int year, int month) => DateTime(year, month + 1, 0);

  Widget trendForMonth(int month) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: TrendChart(
              journalId: journalId,
              start: DateTime(2026, month, 1),
              end: lastDayOfMonth(2026, month),
            ),
          ),
        ),
      );

  // 先尝试 pumpAndSettle；数据加载若依赖真实异步（drift 内存库/隔离线程），
  // 转 runAsync 真实等待 + 定时推进；动画持续未收敛则固定多次 pump。
  Future<void> settle(WidgetTester tester) async {
    bool ok = true;
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
    } on FlutterError {
      ok = false;
    }
    if (!ok) {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      try {
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 3),
        );
      } on FlutterError {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }
    }
  }

  group('TrendChart 区间/账本参数变化重载（V2 刷新链探针）', () {
    testWidgets('初始渲染有数据月份：8 月出图（无「暂无数据」、有「总支出」）',
        (tester) async {
      await tester.runAsync(() async {
        await register();
        await seed();
      });

      await tester.pumpWidget(trendForMonth(8));
      await settle(tester);

      expect(find.text('暂无数据'), findsNothing);
      expect(find.textContaining('总支出'), findsWidgets);
    });

    testWidgets('切到空月份参数变化触发重载：9 月应显示「暂无数据」',
        (tester) async {
      await tester.runAsync(() async {
        await register();
        await seed();
      });

      await tester.pumpWidget(trendForMonth(8));
      await settle(tester);
      expect(find.text('暂无数据'), findsNothing);

      // State 复用 + didUpdateWidget：区间改为 9 月必须重载，不得沿用 8 月旧数据。
      await tester.pumpWidget(trendForMonth(9));
      await settle(tester);

      expect(find.text('暂无数据'), findsOneWidget);
    });

    testWidgets('切回有数据月份恢复：8 月「暂无数据」消失、总支出复现',
        (tester) async {
      await tester.runAsync(() async {
        await register();
        await seed();
      });

      await tester.pumpWidget(trendForMonth(8));
      await settle(tester);

      await tester.pumpWidget(trendForMonth(9));
      await settle(tester);
      expect(find.text('暂无数据'), findsOneWidget);

      await tester.pumpWidget(trendForMonth(8));
      await settle(tester);
      expect(find.text('暂无数据'), findsNothing);
      expect(find.textContaining('总支出'), findsWidgets);
    });
  });
}
