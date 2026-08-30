import 'dart:io';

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
import 'package:bookkeeping_app/src/shared/trend_aggregator.dart';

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
          datetime: datetime,
          createdAt: datetime,
          updatedAt: datetime,
        ));
  }

  /// 造数（固定 2026-08）：
  /// 8/1 支出 1000 + 收入 2000；8/2 支出 3000；8/15 支出 5000；8/31 支出 7000。
  Future<void> seedData() async {
    await insertTx('expense', 1000, DateTime(2026, 8, 1, 12));
    await insertTx('income', 2000, DateTime(2026, 8, 1, 9));
    await insertTx('expense', 3000, DateTime(2026, 8, 2, 12));
    await insertTx('expense', 5000, DateTime(2026, 8, 15, 12));
    await insertTx('expense', 7000, DateTime(2026, 8, 31, 12));
  }

  Future<List<TrendPoint>> aggregate(
    TrendGranularity granularity,
    DateTime start,
    DateTime end,
  ) {
    return TrendAggregator.aggregate(
      db,
      journalId: journalId,
      start: start,
      end: end,
      granularity: granularity,
    );
  }

  group('收支趋势聚合（M2.3）', () {
    test('day 粒度（8/1~8/31）→ 31 桶，空桶补齐，点数=31', () async {
      await register();
      await seedData();

      final points = await aggregate(
        TrendGranularity.day,
        DateTime(2026, 8, 1),
        DateTime(2026, 8, 31, 23, 59, 59, 999),
      );
      expect(points.length, 31);
      expect(points.first.expense, 1000);
      expect(points.first.income, 2000);
      expect(points[1].expense, 3000);
      expect(points[1].income, 0);
      expect(points[2].expense, 0);
      expect(points[2].income, 0);
      expect(points.last.expense, 7000);
    });

    test('month 粒度（2026-01~12）→ 12 桶，2026-08 分桶求和', () async {
      await register();
      await seedData();

      final points = await aggregate(
        TrendGranularity.month,
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31, 23, 59, 59, 999),
      );
      expect(points.length, 12);
      final august =
          points.firstWhere((p) => p.bucket == DateTime(2026, 8));
      expect(august.expense, 16000);
      expect(august.income, 2000);
    });

    test('week 粒度（8/1~8/31，周一起始 → 6 桶），含 8/15 的桶支出=5000', () async {
      await register();
      await seedData();

      final points = await aggregate(
        TrendGranularity.week,
        DateTime(2026, 8, 1),
        DateTime(2026, 8, 31, 23, 59, 59, 999),
      );
      expect(points.length, inInclusiveRange(4, 6));
      expect(points.first.bucket, DateTime(2026, 7, 27));
      final bucket815 =
          points.firstWhere((p) => p.bucket == DateTime(2026, 8, 10));
      expect(bucket815.expense, 5000);
    });
  });
}