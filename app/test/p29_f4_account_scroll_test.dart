import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/day_group_header.dart';
import 'package:suiyin_ledger/src/shared/ui/tx_list_tile.dart';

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
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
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
    await auth.register('p29-f4-user', 'pw123');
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

  Future<void> pumpDetail(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: AccountDetailScreen(accountId: accountId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('整页滚动：卡面与折线纳入滚动域，随流水一起上移', (tester) async {
    await register();
    final now = DateTime.now();
    for (var day = 1; day <= 25; day++) {
      await transactions.add(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 100 + day,
        datetime: DateTime(now.year, now.month, day, 12),
      );
    }
    await pumpDetail(tester);

    // 同一滚动视图承载卡面 / 折线 / 流水。
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(AccountBalanceCard),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(LineChart),
      ),
      findsOneWidget,
    );
    expect(find.byType(DayGroupHeader), findsWidgets);

    // 未新增下拉刷新（原页面没有）。
    expect(find.byType(RefreshIndicator), findsNothing);

    final cardBefore = tester.getTopLeft(find.byType(AccountBalanceCard)).dy;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pumpAndSettle();
    final cardAfter = tester.getTopLeft(find.byType(AccountBalanceCard)).dy;

    expect(cardAfter, lessThan(cardBefore),
        reason: '卡面应随流水一起滚动上移，而非固定');

    // 滚动后露出的流水行（SliverList 懒构建，滚动到位才出现）。
    expect(find.byType(TxListTile), findsWidgets);

    // 底部操作栏保持固定（不随滚动移动）。
    final editButton = find.text('编辑');
    expect(editButton, findsOneWidget);
    expect(tester.getBottomLeft(editButton).dy, greaterThan(600),
        reason: '底部操作栏应固定在屏幕底部');
  });

  testWidgets('空态：无流水时显示「本账户暂无流水」且可滚动', (tester) async {
    await register();
    await pumpDetail(tester);

    expect(find.text('本账户暂无流水'), findsOneWidget);
    expect(find.byType(DayGroupHeader), findsNothing);
    expect(find.byType(TxListTile), findsNothing);
    // 空态下同样可滚动（AlwaysScrollableScrollPhysics）且无新增下拉刷新。
    expect(find.byType(RefreshIndicator), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('本账户暂无流水'), findsOneWidget);
  });

  testWidgets('PillTabs 文本继承主题字体族（避免裸 TextStyle 丢 fontFamily）',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'serif'),
        home: const Scaffold(
          body: PillTabs(
            items: ['支出', '收入'],
            selectedIndex: 0,
            onChanged: _noop,
          ),
        ),
      ),
    );

    final animated = tester.widget<AnimatedDefaultTextStyle>(
      find
          .descendant(
            of: find.byType(PillTabs),
            matching: find.byType(AnimatedDefaultTextStyle),
          )
          .first,
    );
    expect(animated.style.fontFamily, 'serif',
        reason: 'PillTabs 文本应保留主题字体族，渲染/自定义字体时才可读');
    expect(animated.style.fontSize, 13.5);
  });
}

void _noop(int _) {}
