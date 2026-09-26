import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/reports/category_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/day_group_header.dart';

import 'support/render_helper.dart';

/// 三十期 F2 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p30_render';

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

  group('F2-1 日头形态：横向铺满 + 左日期右金额 + 上下居中', () {
    testWidgets('占满可用宽度、无窄药丸容器、两行文字上下对齐', (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: const Scaffold(
            body: DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
          ),
        ),
      );

      final header = find.byType(DayGroupHeader);
      // 横向铺满：占满可用宽度 400，且不再有内容自适应窄药丸。
      expect(tester.getSize(header).width, closeTo(400, 0.5));
      expect(
        find.descendant(of: header, matching: find.byType(Container)),
        findsNothing,
        reason: '不再有窄药丸 Container 背景',
      );
      expect(
        find.descendant(of: header, matching: find.byType(Center)),
        findsNothing,
        reason: '不再整体居中',
      );

      // 左日期、右金额，左右各内缩 16（三十二期 F1 恢复）。
      final dayRect = tester.getRect(find.text('2026-09-24'));
      final totalRect = tester.getRect(find.text('-¥35.50'));
      expect(dayRect.left, closeTo(AppTokens.dayHeaderInset, 0.5));
      expect(totalRect.right, closeTo(400 - AppTokens.dayHeaderInset, 0.5));
      // 上下居中：两行文字垂直中心一致。
      expect(dayRect.center.dy, closeTo(totalRect.center.dy, 0.01));
    });
  });

  // 三十一期 F1（I1/D2/D3，含纠偏）：推翻「上6/下2 非对称留白」，改为固定紧凑
  // 高度 + 文字在隔断内上下居中。三十二期 F1：在原版 28 基础上再压到 22。
  group('F2-2 → p31-F1 → p32-F1 纵向：固定紧凑高度(22) + 文字上下居中', () {
    testWidgets('高度固定为 dayHeaderHeight=22（明显矮于原版28），文字居中且上下留白相等',
        (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: const Scaffold(
            body: DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
          ),
        ),
      );

      // 固定紧凑高度：三十二期 F1 取 22（原版 28 → 22，明显更矮）。
      expect(AppTokens.dayHeaderHeight, 22);
      final headerRect = tester.getRect(find.byType(DayGroupHeader));
      expect(headerRect.height, closeTo(AppTokens.dayHeaderHeight, 0.01));
      expect(headerRect.height, lessThan(28), reason: '高度必须明显小于原版 28');
      expect(headerRect.height, lessThanOrEqualTo(24));

      // 文字在隔断内上下居中：上留白 = 下留白。
      final dayRect = tester.getRect(find.text('2026-09-24'));
      final totalRect = tester.getRect(find.text('-¥35.50'));
      final topGap = dayRect.top - headerRect.top;
      final bottomGap = headerRect.bottom - dayRect.bottom;
      expect(topGap, closeTo(bottomGap, 0.01));
      expect(dayRect.center.dy, closeTo(headerRect.center.dy, 0.01));
      expect(totalRect.center.dy, closeTo(headerRect.center.dy, 0.01));

      // 不紧贴上下边缘：文字行盒（约 20，含主题 1.45 行距）上下各留 >0。
      // 「可见字形留白 ≥5px」由 p31 渲染图逐像素断言（见 p31_f1_day_header_test）。
      expect(topGap, greaterThan(0));
      expect(bottomGap, greaterThan(0));

      // 三十二期 F1：仅保留一层「左右内缩」的水平 Padding（不再有旧的
      // 非对称上下 Padding）；左右数值 = dayHeaderInset。
      final paddings = find.descendant(
        of: find.byType(DayGroupHeader),
        matching: find.byType(Padding),
      );
      expect(paddings, findsOneWidget);
      final pad = tester.widget<Padding>(paddings).padding
          as EdgeInsets;
      expect(pad.left, AppTokens.dayHeaderInset);
      expect(pad.right, AppTokens.dayHeaderInset);
      expect(pad.top, 0);
      expect(pad.bottom, 0);
    });
  });

  group('F2-3 四页共用共享日头（渲染核验 PNG）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;
    late int accountId;
    late int foodId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p30-f2', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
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
      foodId = (await container
              .read(categoriesControllerProvider.notifier)
              .create(
                journalId: journalId,
                name: '餐饮',
                type: 'expense',
                icon: 'material:restaurant',
              ))
          .id;
      final now = DateTime.now();
      await container.read(transactionsControllerProvider.notifier).add(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 3550,
            categoryId: foodId,
            datetime: DateTime(now.year, now.month, 5, 12),
          );
      await container.read(transactionsControllerProvider.notifier).add(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 1200,
            categoryId: foodId,
            datetime: DateTime(now.year, now.month, 20, 12),
          );
      await container.read(categoriesControllerProvider.notifier).load();
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<File> render(
      WidgetTester tester,
      Widget page,
      String name, {
      Size size = const Size(420, 360),
    }) =>
        renderToPng(
          tester,
          UncontrolledProviderScope(
            container: container,
            child: Theme(
              data: _cjkTheme(AppTheme.light(Colors.teal)),
              child: page,
            ),
          ),
          '$_outDir/$name',
          size: size,
        );

    testWidgets('账单页顶栏下的日头出图', (tester) async {
      final file =
          await render(tester, const LedgerScreen(), 'p30_f2_ledger.png');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('账户二级页日头出图', (tester) async {
      final file = await render(
        tester,
        AccountDetailScreen(accountId: accountId),
        'p30_f2_account_detail.png',
        size: const Size(420, 820),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('分类流水页日头出图', (tester) async {
      final now = DateTime.now();
      final file = await render(
        tester,
        CategoryTransactionsScreen(
          title: '餐饮',
          categoryIds: {foodId},
          start: DateTime(now.year, now.month, 1),
          end: DateTime(now.year, now.month, 28, 23, 59, 59),
          type: 'expense',
        ),
        'p30_f2_category_transactions.png',
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('预算流水页日头出图', (tester) async {
      final budgets = container.read(budgetsControllerProvider.notifier);
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.load();
      final brief = budgets.state.single;
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: brief.journalId,
        categoryIds: brief.categoryIds,
        period: brief.period,
        periodStart: brief.periodStart,
      );
      final file = await render(
        tester,
        BudgetTransactionsScreen(budget: brief, spent: spent),
        'p30_f2_budget_transactions.png',
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
