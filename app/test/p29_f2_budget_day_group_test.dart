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
import 'package:suiyin_ledger/src/features/budgets/budget_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/day_group_header.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';
import 'package:suiyin_ledger/src/shared/ui/tx_list_tile.dart';

import 'support/render_helper.dart';

/// 二十九期 F2 渲染核验输出（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _png = '/home/pancake/p29_render/p29_f2_budget_day_group.png';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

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
  late BudgetsController budgets;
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
    budgets = container.read(budgetsControllerProvider.notifier);

    await auth.register('p29-f2-user', 'pw123');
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
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('预算流水页按天分组 + 行内显示该笔分类图标', (tester) async {
    final foodId = await categories.create(
      journalId: journalId,
      name: '饮食',
      type: 'expense',
      icon: 'material:restaurant',
    );
    final milkTeaId = await categories.create(
      journalId: journalId,
      name: '奶茶',
      type: 'expense',
      parentId: foodId.id,
      icon: 'material:local_cafe',
    );
    await budgets.create(
      journalId: journalId,
      categoryIds: [foodId.id],
      period: BudgetPeriod.month,
      amount: 100000,
    );
    await budgets.load();
    final brief = budgets.state.single;

    final now = DateTime.now();
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: 100,
      categoryId: milkTeaId.id,
      datetime: DateTime(now.year, now.month, 5, 12),
    );
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: 30,
      categoryId: foodId.id,
      datetime: DateTime(now.year, now.month, 3, 12),
    );
    await categories.load();

    final spent = await BudgetsController.spentThisPeriod(
      db,
      journalId: brief.journalId,
      categoryIds: brief.categoryIds,
      period: brief.period,
      periodStart: brief.periodStart,
    );

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: BudgetTransactionsScreen(budget: brief, spent: spent),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 两笔各占一天 → 两个共享日头（倒序：5 日在前）。
    expect(find.byType(DayGroupHeader), findsNWidgets(2));
    expect(find.byType(TxListTile), findsNWidgets(2));
    // 行内图标取自该笔实际分类（父/子各一）。
    expect(
      find.byWidgetPredicate(
        (w) => w is StoredIcon && w.stored == 'material:restaurant',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is StoredIcon && w.stored == 'material:local_cafe',
      ),
      findsOneWidget,
    );
    // 日头当日合计（各一笔支出）。
    expect(find.text('-¥1.00'), findsNWidgets(2));
    expect(find.text('-¥0.30'), findsNWidgets(2));
  });

  testWidgets('预算流水页按天分组渲染核验 PNG（中文可读）', (tester) async {
    final foodId = await categories.create(
      journalId: journalId,
      name: '饮食',
      type: 'expense',
      icon: 'material:restaurant',
    );
    final milkTeaId = await categories.create(
      journalId: journalId,
      name: '奶茶',
      type: 'expense',
      parentId: foodId.id,
      icon: 'material:local_cafe',
    );
    await budgets.create(
      journalId: journalId,
      categoryIds: [foodId.id],
      period: BudgetPeriod.month,
      amount: 100000,
    );
    await budgets.load();
    final brief = budgets.state.single;

    final now = DateTime.now();
    final day0 = DateTime(now.year, now.month, now.day, 12);
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: 3550,
      categoryId: milkTeaId.id,
      datetime: day0,
    );
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: 1280,
      categoryId: foodId.id,
      datetime: day0.subtract(const Duration(days: 1)),
    );
    await transactions.add(
      journalId: journalId,
      accountId: accountId,
      type: 'expense',
      amount: 660,
      categoryId: foodId.id,
      datetime: day0.subtract(const Duration(days: 2)),
    );
    await categories.load();

    final spent = await BudgetsController.spentThisPeriod(
      db,
      journalId: brief.journalId,
      categoryIds: brief.categoryIds,
      period: brief.period,
      periodStart: brief.periodStart,
    );

    final file = await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: BudgetTransactionsScreen(budget: brief, spent: spent),
        ),
      ),
      _png,
      size: const Size(420, 760),
    );
    expect(file.path, _png);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });
}
