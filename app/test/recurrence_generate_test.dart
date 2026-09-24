import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/recurrence_management_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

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
  late int categoryId;
  late RecurrenceService service;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    await auth.register('recur-generate', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(journalId: journalId, name: '现金', type: 'cash');
    accountId = account.id;
    final category = await container
        .read(categoriesControllerProvider.notifier)
        .create(journalId: journalId, name: '房租', type: 'expense');
    categoryId = category.id;
    service = RecurrenceService(db);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Transaction> seedRule({
    required DateTime datetime,
    required Recurrence rec,
    int? categoryIdOverride,
    int? accountIdOverride,
    int journalIdOverride = 0,
    int amount = 2000,
  }) async {
    final now = DateTime.now();
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalIdOverride == 0 ? journalId : journalIdOverride,
            accountId: accountIdOverride ?? accountId,
            type: 'expense',
            amount: amount,
            categoryId: Value(categoryIdOverride ?? categoryId),
            datetime: datetime,
            note: const Value('伙食'),
            recurrence: Value(jsonEncode(rec.toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
    return (await (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<List<Transaction>> allTx() => db.select(db.transactions).get();

  group('单条规则手动生成（二十六期 F5）', () {
    test('到期补齐：生成正确条数/日期，且连点两次不重复', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      final now = DateTime(2026, 3, 10, 8);

      final first = await service.generateForRule(source.id, now: now);
      expect(first.generated, 3);
      final after = await allTx();
      expect(after, hasLength(4));
      final dates = after.map((t) => t.datetime).toList()..sort();
      expect(dates, [
        DateTime(2026, 3, 7, 8),
        DateTime(2026, 3, 8, 8),
        DateTime(2026, 3, 9, 8),
        DateTime(2026, 3, 10, 8),
      ]);

      // 第二次：已最新 → 0，且总数不变（幂等，不重复）。
      final second = await service.generateForRule(source.id, now: now);
      expect(second.generated, 0);
      expect(second.isUpToDate, isTrue);
      expect(await allTx(), hasLength(4));
    });

    test('账单流水出现且账户余额正确（源 + 生成共 4 笔支出 × 2000）', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      await service.generateForRule(source.id, now: DateTime(2026, 3, 10, 8));

      await container.read(transactionsControllerProvider.notifier).load();
      final txs = container.read(transactionsControllerProvider);
      expect(txs.where((t) => t.type == 'expense'), hasLength(4));

      await container.read(accountsControllerProvider.notifier).load();
      final account = container
          .read(accountsControllerProvider)
          .firstWhere((a) => a.id == accountId);
      expect(account.balance, -8000);
    });

    test('auto=false 也能手动生成（手动不受自动开关限制）', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: false),
      );
      final outcome =
          await service.generateForRule(source.id, now: DateTime(2026, 3, 9, 8));
      expect(outcome.generated, 2);
    });

    test('未到期：生成 0 且明确「已是最新」', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 10, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      final outcome =
          await service.generateForRule(source.id, now: DateTime(2026, 3, 10, 8));
      expect(outcome.generated, 0);
      expect(outcome.isUpToDate, isTrue);
      expect(await allTx(), hasLength(1));
    });

    test('停用规则：跳过生成', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, enabled: false, auto: true),
      );
      final outcome =
          await service.generateForRule(source.id, now: DateTime(2026, 3, 10, 8));
      expect(outcome.disabled, isTrue);
      expect(outcome.generated, 0);
      expect(await allTx(), hasLength(1));
    });

    test('分类已删除：给出可见原因且不生成', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        categoryIdOverride: 999999,
      );
      final outcome =
          await service.generateForRule(source.id, now: DateTime(2026, 3, 10, 8));
      expect(outcome.blockedReason, '分类已删除，无法生成');
      expect(await allTx(), hasLength(1));
    });

    test('账户已删除：给出可见原因且不生成', () async {
      final source = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        accountIdOverride: 999999,
      );
      final outcome =
          await service.generateForRule(source.id, now: DateTime(2026, 3, 10, 8));
      expect(outcome.blockedReason, '账户已删除，无法生成');
      expect(await allTx(), hasLength(1));
    });

    test('启动与手动共用幂等：先手动则启动为 0；反之亦然', () async {
      final a = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      expect(
        (await service.generateForRule(a.id, now: DateTime(2026, 3, 10, 8)))
            .generated,
        3,
      );
      // 启动路径不应重复。
      expect(await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8)), 0);

      final b = await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        amount: 3000,
      );
      expect(await service.generateDueOnLaunch(now: DateTime(2026, 3, 10, 8)), 3);
      expect(
        (await service.generateForRule(b.id, now: DateTime(2026, 3, 10, 8)))
            .generated,
        0,
      );
    });

    test('大批量：单次生成 1300 期不被 120 截断，余额一次性重算正确', () async {
      final now = DateTime(2026, 3, 10, 8);
      final source = await seedRule(
        datetime: now.subtract(const Duration(days: 1300)),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

      final outcome = await service.generateForRule(source.id, now: now);
      expect(outcome.generated, 1300, reason: '不应再有 120 条上限');
      expect(await allTx(), hasLength(1301));

      // 再次调用幂等：不重复生成。
      final again = await service.generateForRule(source.id, now: now);
      expect(again.generated, 0);
      expect(await allTx(), hasLength(1301));

      // 余额 = 源 1 条 + 生成 1300 条，共 1301 笔支出 × 2000 分。
      final account = await (db.select(db.accounts)
            ..where((a) => a.id.equals(accountId)))
          .getSingle();
      expect(account.balance, -2602000);
    });

    test('启动生成：1000+ 期同样不被 120 截断（与手动共用实现）', () async {
      final now = DateTime(2026, 3, 10, 8);
      await seedRule(
        datetime: now.subtract(const Duration(days: 1000)),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      expect(await service.generateDueOnLaunch(now: now), 1000);
      expect(await allTx(), hasLength(1001));
    });
  });

  group('全部规则生成（二十六期 F5）', () {
    test('到期生成 + 未到期计入「已最新」 + 分类缺失计入 errors', () async {
      await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      await seedRule(
        datetime: DateTime(2026, 3, 10, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        amount: 3000,
      );
      await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        categoryIdOverride: 999999,
      );

      final summary =
          await service.generateAllDue(now: DateTime(2026, 3, 10, 8));
      expect(summary.created, 3, reason: '一条正常规则共补 3 期');
      expect(summary.unchanged, 1, reason: '未到期规则');
      expect(summary.errors, hasLength(1));
      expect(summary.errors.single, contains('分类已删除'));
    });

    test('journalId 过滤：其它账本规则不被生成', () async {
      final otherJournal = await db.into(db.journals).insert(
            JournalsCompanion.insert(
              ownerUserId: 1,
              name: '其它账本',
              createdAt: DateTime.now(),
            ),
          );
      final otherAccount = await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              journalId: otherJournal,
              name: '其它现金',
              type: 'cash',
            ),
          );
      await seedRule(
        datetime: DateTime(2026, 3, 7, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        journalIdOverride: otherJournal,
        accountIdOverride: otherAccount,
        categoryIdOverride: null,
      );
      // 本账本无规则。
      final summary = await service.generateAllDue(
        now: DateTime(2026, 3, 10, 8),
        journalId: journalId,
      );
      expect(summary.created, 0);
      // 其它账本的源流水仍只有 1 条。
      final others = await (db.select(db.transactions)
            ..where((t) => t.journalId.equals(otherJournal)))
          .get();
      expect(others, hasLength(1));
    });

    test('摘要：created/unchanged/disabled/errors 统计正确', () async {
      final now = DateTime(2026, 3, 10, 8);
      // 到期 5 期
      await seedRule(
        datetime: DateTime(2026, 3, 5, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      // 未到期 → unchanged
      await seedRule(
        datetime: DateTime(2026, 3, 10, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        amount: 3000,
      );
      // 已停用 → disabled
      await seedRule(
        datetime: DateTime(2026, 3, 1, 8),
        rec: const Recurrence(freq: 'daily', day: 0, enabled: false, auto: true),
        amount: 4000,
      );
      // 分类缺失 → errors
      await seedRule(
        datetime: DateTime(2026, 3, 5, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        categoryIdOverride: 999999,
        amount: 5000,
      );

      final summary = await service.generateAllDue(now: now);
      expect(summary.created, 5);
      expect(summary.unchanged, 1);
      expect(summary.disabled, 1);
      expect(summary.errors, hasLength(1));
      expect(summary.errors.single, contains('分类已删除'));
    });
  });

  group('周期管理页入口（二十六期 F5）', () {
    Future<void> pumpScreen(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: RecurrenceManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> settleSnackbar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('行内立即生成：生成并刷新记录数，连点不重复', (tester) async {
      final now = DateTime.now();
      // 源规则在 3 天前，确保有 3 期到期。
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day - 3, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );

      await pumpScreen(tester);
      expect(find.text('立即生成'), findsOneWidget);
      expect(find.text('尚未生成，可点此生成'), findsOneWidget);

      await tester.tap(find.text('立即生成'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已生成'), findsWidgets);
      final count = (await allTx()).length;
      expect(count, 4);

      await settleSnackbar(tester);
      await tester.tap(find.text('立即生成'));
      await tester.pumpAndSettle();
      expect(find.text('已是最新，无需生成'), findsOneWidget);
      expect(await allTx(), hasLength(4), reason: '重复点击不产生重复流水');
    });

    testWidgets('未到期：点立即生成给出「已是最新」提示', (tester) async {
      final now = DateTime.now();
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      await pumpScreen(tester);

      await tester.tap(find.text('立即生成'));
      await tester.pumpAndSettle();
      expect(find.text('已是最新，无需生成'), findsOneWidget);
      expect(await allTx(), hasLength(1));
    });

    testWidgets('顶部「全部生成到期的规则」给出摘要', (tester) async {
      final now = DateTime.now();
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day - 2, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        amount: 3000,
      );
      await pumpScreen(tester);

      expect(find.text('全部生成到期的规则'), findsOneWidget);
      await tester.tap(find.text('全部生成到期的规则'));
      await tester.pumpAndSettle();

      expect(find.textContaining('共生成 2 条'), findsOneWidget);
      expect(find.textContaining('1 条已最新'), findsOneWidget);
    });

    testWidgets('分类缺失：行内生成给出可见失败反馈', (tester) async {
      final now = DateTime.now();
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day - 2, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
        categoryIdOverride: 999999,
      );
      await pumpScreen(tester);

      await tester.tap(find.text('立即生成'));
      await tester.pumpAndSettle();
      expect(find.text('分类已删除，无法生成'), findsOneWidget);
      expect(await allTx(), hasLength(1));
    });

    testWidgets('大批量生成：按钮 loading、连点不重复', (tester) async {
      final now = DateTime.now();
      await seedRule(
        datetime: DateTime(now.year, now.month, now.day - 1300, 8),
        rec: const Recurrence(freq: 'daily', day: 0, auto: true),
      );
      await pumpScreen(tester);

      await tester.tap(find.text('立即生成'));
      await tester.pump(); // 进入「生成中」帧

      expect(find.text('生成中…'), findsWidgets, reason: '生成期间应显示 loading');
      final loadingBtn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('生成中…'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(loadingBtn.onPressed, isNull, reason: '生成期间按钮应禁用');

      // 生成途中再次点击（此时按钮已禁用，且内部 guard 兜底）。
      await tester.tap(find.text('生成中…'), warnIfMissed: false);

      await tester.pumpAndSettle();
      expect(find.textContaining('已生成 1300 条'), findsWidgets);
      expect(await allTx(), hasLength(1301), reason: '连点不得产生重复流水');
    });
  });
}
