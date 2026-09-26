import 'dart:io';
import 'dart:ui' as ui;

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

/// 三十一期 F1 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p31_render';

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

  // 三十一期 F1：全站按天隔断复用共享 DayGroupHeader，改一处即全站生效。
  // 受影响的四个消费页：账单页、账户二级页、分类流水页、预算流水页。
  group('p31-F1 使用页回归：四页共享日头均为固定紧凑高度', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;
    late int accountId;
    late int foodId;
    late BudgetBrief budget;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p31-f1', 'pw');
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
      final budgets = container.read(budgetsControllerProvider.notifier);
      await budgets.create(
        journalId: journalId,
        categoryIds: [foodId],
        period: BudgetPeriod.month,
        amount: 100000,
      );
      await budgets.load();
      budget = budgets.state.single;
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> pumpPage(WidgetTester tester, Widget page) async {
      await loadChineseFont();
      await loadLatinFont();
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _cjkTheme(AppTheme.light(Colors.teal)),
            home: page,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectFixedHeightHeaders() {
      final headers = find.byType(DayGroupHeader);
      expect(headers, findsWidgets, reason: '该页应出现共享按天隔断');
      for (final e in headers.evaluate()) {
        final size = (e.renderObject! as RenderBox).size;
        expect(size.height, closeTo(AppTokens.dayHeaderHeight, 0.01));
      }
    }

    testWidgets('账单页', (tester) async {
      await pumpPage(tester, const LedgerScreen());
      expectFixedHeightHeaders();
    });

    testWidgets('账户二级页', (tester) async {
      await pumpPage(tester, AccountDetailScreen(accountId: accountId));
      expectFixedHeightHeaders();
    });

    testWidgets('分类流水页', (tester) async {
      final now = DateTime.now();
      await pumpPage(
        tester,
        CategoryTransactionsScreen(
          title: '餐饮',
          categoryIds: {foodId},
          start: DateTime(now.year, now.month, 1),
          end: DateTime(now.year, now.month, 28, 23, 59, 59),
          type: 'expense',
        ),
      );
      expectFixedHeightHeaders();
    });

    testWidgets('预算流水页', (tester) async {
      final spent = await BudgetsController.spentThisPeriod(
        db,
        journalId: budget.journalId,
        categoryIds: budget.categoryIds,
        period: budget.period,
        periodStart: budget.periodStart,
      );
      await pumpPage(
        tester,
        BudgetTransactionsScreen(budget: budget, spent: spent),
      );
      expectFixedHeightHeaders();
    });
  });

  // 渲染核验：账单页含多个按天隔断；并给出与「旧版(上6/下2)」的并排对比。
  group('p31-F1 渲染核验 PNG（中文可读）', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p31-f1r', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      final journalId = journals.currentJournalId!;
      final account = await container
          .read(accountsControllerProvider.notifier)
          .create(
            journalId: journalId,
            name: '现金',
            type: 'cash',
            initialBalance: 100000000,
          );
      final foodId = (await container
              .read(categoriesControllerProvider.notifier)
              .create(
                journalId: journalId,
                name: '餐饮',
                type: 'expense',
                icon: 'material:restaurant',
              ))
          .id;
      final salaryId = (await container
              .read(categoriesControllerProvider.notifier)
              .create(
                journalId: journalId,
                name: '工资',
                type: 'income',
                icon: 'material:payments',
              ))
          .id;
      final now = DateTime.now();
      final txs = container.read(transactionsControllerProvider.notifier);
      await txs.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3550,
        categoryId: foodId,
        datetime: DateTime(now.year, now.month, 20, 12),
      );
      await txs.add(
        journalId: journalId,
        accountId: account.id,
        type: 'income',
        amount: 1200,
        categoryId: salaryId,
        datetime: DateTime(now.year, now.month, 19, 9),
      );
      await txs.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 880,
        categoryId: foodId,
        datetime: DateTime(now.year, now.month, 18, 20),
      );
      await container.read(categoriesControllerProvider.notifier).load();
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('账单页含多个按天隔断（新版 p31-F1）', (tester) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const LedgerScreen(),
          ),
        ),
        '$_outDir/p31_f1_ledger_new.png',
        size: const Size(420, 760),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('新旧隔断并排对比（同字号/同位置，仅留白与高度不同）', (tester) async {
      // 旧版实现（三十期 F2）：非对称 Padding(top6/bottom2) + Row。下方一条半透明
      // 参考线标出隔断上下边界，便于核对「上留白=下留白」。
      Widget oldHeader() => Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Row(
              children: const [
                Text(
                  '2026-09-20',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textSecondary,
                  ),
                ),
                Spacer(),
                Text(
                  '-¥35.50',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ],
            ),
          );

      Widget panel(String label, Widget header, Color bandColor) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: bandColor,
                  border: Border.all(color: AppTokens.hairline),
                ),
                child: header,
              ),
            ],
          );

      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: Scaffold(
            backgroundColor: AppTokens.bg,
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  panel(
                    '旧版：高 28（上留白6 / 下留白2，文字偏下）',
                    oldHeader(),
                    const Color(0x221B1F27),
                  ),
                  const SizedBox(height: 10),
                  panel(
                    '新版（p31-F1 固定高度，三十二期 F1 起压缩到 '
                    '${AppTokens.dayHeaderHeight.toInt()}，文字上下居中）',
                    const DayGroupHeader(
                      day: '2026-09-20',
                      totalText: '-¥35.50',
                    ),
                    const Color(0x15128B6B),
                  ),
                ],
              ),
            ),
          ),
        ),
        '$_outDir/p31_f1_compare_v2.png',
        size: const Size(420, 190),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('可见留白逐像素：高 26 时字迹上下各 ≥5px', (tester) async {
      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: const Scaffold(
            body: DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
          ),
        ),
        '$_outDir/p31_f1_ink_gap.png',
        size: Size(420, AppTokens.dayHeaderHeight),
      );
      expect(file.existsSync(), isTrue);

      var firstInk = -1;
      var lastInk = -1;
      late int imgHeight;
      await tester.runAsync(() async {
        final bytes = file.readAsBytesSync();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        imgHeight = image.height;
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final rgba = data!.buffer.asUint8List();
        final w = image.width;
        final h = image.height;
        for (var y = 0; y < h; y++) {
          var hasInk = false;
          for (var x = 0; x < w; x++) {
            final i = (y * w + x) * 4;
            // 背景 AppTokens.bg≈(244,246,248)；日期/金额字色明显更深。
            if (rgba[i] < 200 && rgba[i + 1] < 200 && rgba[i + 2] < 200) {
              hasInk = true;
              break;
            }
          }
          if (hasInk) {
            if (firstInk < 0) firstInk = y;
            lastInk = y;
          }
        }
        image.dispose();
      });

      expect(imgHeight, AppTokens.dayHeaderHeight);
      final topVisible = firstInk;
      final bottomVisible = imgHeight - 1 - lastInk;
      expect(topVisible, greaterThanOrEqualTo(5),
          reason: '字迹距上边缘可见留白 ≥5px（实际 $topVisible）');
      expect(bottomVisible, greaterThanOrEqualTo(5),
          reason: '字迹距下边缘可见留白 ≥5px（实际 $bottomVisible）');
    });
  });
}
