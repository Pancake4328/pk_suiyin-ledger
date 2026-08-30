import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/reports/monthly_overview_card.dart';
import 'package:bookkeeping_app/src/shared/money_aggregator.dart';
import 'package:bookkeeping_app/src/shared/time_range_selector.dart';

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
  late AuthController auth;
  late JournalsController journals;
  late int journalId;
  late int accountId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('report-user', 'pw123');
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
          datetime: datetime,
          createdAt: datetime,
          updatedAt: datetime,
        ));
  }

  Future<void> seedData() async {
    // 当月 8 月：15 笔支出合计 45000，10 笔收入合计 80000。
    for (var day = 1; day <= 15; day++) {
      await insertTx('expense', 3000, DateTime(2026, 8, day, 12));
    }
    for (var day = 1; day <= 10; day++) {
      await insertTx('income', 8000, DateTime(2026, 8, day + 15, 9));
    }
    // 上月 7 月：5 笔支出合计 30000。
    for (var day = 1; day <= 5; day++) {
      await insertTx('expense', 6000, DateTime(2026, 7, day, 12));
    }
  }

  DateTime monthEnd(DateTime month) =>
      DateTime(month.year, month.month + 1, 1)
          .subtract(const Duration(microseconds: 1));

  group('报表模块（M2.1）', () {
    test('MoneyAggregator.sumByType：当月按类型聚合且排除上月', () async {
      await register();
      await seedData();

      final aug = await MoneyAggregator.sumByType(
        db,
        journalId: journalId,
        start: DateTime(2026, 8, 1),
        end: monthEnd(DateTime(2026, 8)),
      );
      expect(aug['expense'], 45000);
      expect(aug['income'], 80000);

      final jul = await MoneyAggregator.sumByType(
        db,
        journalId: journalId,
        start: DateTime(2026, 7, 1),
        end: monthEnd(DateTime(2026, 7)),
      );
      expect(jul['expense'], 30000);
      expect(jul['income'], 0);
    });

    test('MonthlyOverviewData.compute：结余=35000，环比=+50%', () async {
      await register();
      await seedData();

      final data = await MonthlyOverviewData.compute(
        db,
        journalId: journalId,
        month: DateTime(2026, 8, 15),
      );
      expect(data.expense, 45000);
      expect(data.income, 80000);
      expect(data.balance, 35000);
      expect(data.momPercent, 50);
      expect(data.hasMom, isTrue);
    });

    test('MonthlyOverviewData.compute：上月无支出时环比为 null', () async {
      await register();
      await seedData();

      final data = await MonthlyOverviewData.compute(
        db,
        journalId: journalId,
        month: DateTime(2026, 7, 15),
      );
      expect(data.expense, 30000);
      expect(data.income, 0);
      expect(data.balance, -30000);
      expect(data.momPercent, isNull);
      expect(data.hasMom, isFalse);
    });

    testWidgets('时间范围组件：切换上月后区间文本变化', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimeRangeSelector(initialMonth: DateTime(2026, 8, 10)),
          ),
        ),
      );
      expect(find.text('时间区间：2026年8月'), findsOneWidget);

      await tester.tap(find.text('上月'));
      await tester.pump();
      expect(find.text('时间区间：2026年7月'), findsOneWidget);
    });
  });
}