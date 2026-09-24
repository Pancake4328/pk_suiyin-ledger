import 'dart:io';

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
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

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
  late CategoriesController categories;
  late TransactionsController transactions;
  late int journalId;
  late int accountId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    transactions = container.read(transactionsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('ledger-scroll-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );
    accountId = account.id;
    await categories.load();
  }

  Future<void> addExpense(int amount, {DateTime? datetime}) async {
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: amount,
      datetime: datetime ?? DateTime.now(),
    );
  }

  Future<void> pumpLedger(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: LedgerScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('账单页整页滚动（二十六期 F2）', () {
    testWidgets('结构：RefreshIndicator 包住 CustomScrollView，三块头部均在滚动域内', (tester) async {
      await register();
      await pumpLedger(tester);

      expect(find.byType(RefreshIndicator), findsOneWidget);
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(RefreshIndicator),
          matching: find.byType(CustomScrollView),
        ),
        findsOneWidget,
        reason: '下拉刷新必须包住整页滚动视图',
      );
      // 收支结余卡 / 预算卡作为滚动内容（CustomScrollView 后代）。
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('结余'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('本月预算'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('空态：无流水时显示空态，且仍可下拉刷新', (tester) async {
      await register();
      await pumpLedger(tester);

      expect(find.text('本月暂无流水'), findsOneWidget);

      // 内容不足一屏时也能下拉（AlwaysScrollableScrollPhysics）。
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(find.text('本月暂无流水'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsOneWidget);
    });

    testWidgets('有数据：头部随流水一起滚动，底部留白保持 navFloatingInset', (tester) async {
      await register();
      // 造足够多的流水，让整页内容超出一屏，才能验证头部随之滚动。
      final now = DateTime.now();
      for (var day = 1; day <= 25; day++) {
        await addExpense(100, datetime: DateTime(now.year, now.month, day, 12));
      }
      await pumpLedger(tester);

      expect(find.text('-¥1.00'), findsWidgets); // 日合计 + 流水行

      // 底部留白：SliverPadding 使用 16 + navFloatingInset。
      final sliverPadding = tester.widget<SliverPadding>(
        find.byType(SliverPadding).first,
      );
      expect(
        sliverPadding.padding,
        const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          2,
          AppTokens.gapPage,
          16 + AppTokens.navFloatingInset,
        ),
      );

      final headerBefore = tester.getTopLeft(find.text('本月预算')).dy;
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      final headerAfter = tester.getTopLeft(find.text('本月预算')).dy;

      expect(headerAfter, lessThan(headerBefore),
          reason: '预算卡应随流水一起上移，而非固定');
    });

    testWidgets('账户改名：账单页账户名即时更新（响应式，无需重进）', (tester) async {
      await register();
      await addExpense(100);
      await pumpLedger(tester);

      expect(find.textContaining('现金'), findsWidgets);

      // 模拟在设置页改了账户名（走同一 controller 变更数据）。
      await container
          .read(accountsControllerProvider.notifier)
          .update(accountId, name: '招行');
      await tester.pumpAndSettle();

      expect(find.textContaining('招行'), findsWidgets);
      expect(find.textContaining('现金'), findsNothing);
    });

    testWidgets('下拉刷新重新载入新增流水', (tester) async {
      await register();
      await addExpense(100);
      await pumpLedger(tester);
      expect(find.text('-¥1.00'), findsWidgets);

      // 绕过 provider 直接落库一笔新流水，再下拉刷新应被载入。
      final now = DateTime.now();
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              journalId: journalId,
              accountId: accountId,
              type: 'expense',
              amount: 22200,
              datetime: now,
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 直接触发 RefreshIndicator 的回调，验证其确实重新载入流水。
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();

      expect(find.text('-¥222.00'), findsOneWidget);
    });
  });
}
