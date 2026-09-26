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

/// 三十二期 F1 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p32_render';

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

/// 原版（三十期 F2）日头实现：上留白 6 / 下留白 2、无左右内缩、日期 14 金额 12。
/// 仅用于对比图，不参与生产代码。
Widget _originalHeader() => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
            style: TextStyle(fontSize: 12, color: AppTokens.textTertiary),
          ),
        ],
      ),
    );

/// 逐像素扫描 PNG，返回 (字迹距上边缘, 字迹距下边缘) 的可见留白。
Future<(int, int)> _inkGaps(File file) async {
  var firstInk = -1;
  var lastInk = -1;
  final bytes = file.readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final h = image.height;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final rgba = data!.buffer.asUint8List();
  final w = image.width;
  for (var y = 0; y < h; y++) {
    var hasInk = false;
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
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
  return (firstInk, h - 1 - lastInk);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  group('p32-F1 日头三改：字号 / 内缩 / 纵向压缩居中', () {
    testWidgets('日期字号=13（小于分类标题14.5）、金额=12、左右内缩=16、高度=22',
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

      // ① 字号：日期小一档，严格小于下方分类标题；金额沿用原版比例。
      expect(AppTokens.fontGroupTitle, 13);
      expect(AppTokens.fontGroupTitle, lessThan(AppTokens.fontTileTitle));
      final dayText = tester.widget<Text>(find.text('2026-09-24'));
      final totalText = tester.widget<Text>(find.text('-¥35.50'));
      expect(dayText.style?.fontSize, 13);
      expect(dayText.style!.fontSize!, lessThan(AppTokens.fontTileTitle));
      expect(totalText.style?.fontSize, 12);

      // ② 左右内缩：日期/金额起点比卡片左右边界再向内 16。
      expect(AppTokens.dayHeaderInset, 16);
      expect(AppTokens.dayHeaderInset, greaterThan(0));
      expect(dayText.data, isNotNull);
      final headerRect = tester.getRect(find.byType(DayGroupHeader));
      final dayRect = tester.getRect(find.text('2026-09-24'));
      final totalRect = tester.getRect(find.text('-¥35.50'));
      expect(dayRect.left - headerRect.left, closeTo(16, 0.01));
      expect(headerRect.right - totalRect.right, closeTo(16, 0.01));
      // 横向仍铺满、日期靠左 / 金额靠右。
      expect(headerRect.width, closeTo(400, 0.01));

      // ③ 高度：在 28 基础上再压缩到 22（明显更矮），文字上下居中。
      expect(AppTokens.dayHeaderHeight, 22);
      expect(headerRect.height, closeTo(22, 0.01));
      expect(headerRect.height, lessThan(28));
      final topGap = dayRect.top - headerRect.top;
      final bottomGap = headerRect.bottom - dayRect.bottom;
      expect(topGap, closeTo(bottomGap, 0.01));
      expect(dayRect.center.dy, closeTo(headerRect.center.dy, 0.01));
      expect(topGap, greaterThan(0));
      expect(bottomGap, greaterThan(0));
    });

    testWidgets('页面结构：日头条在两卡之间纵向居中（上留白=下留白）', (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 复刻四页结构：上一张卡（margin 0）→ 日头条 → 本日卡（margin 0）。
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: Scaffold(
            body: Column(
              children: [
                Container(key: const Key('cardAbove'), height: 60),
                const DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
                Container(key: const Key('cardBelow'), height: 60),
              ],
            ),
          ),
        ),
      );

      final above = tester.getRect(find.byKey(const Key('cardAbove')));
      final below = tester.getRect(find.byKey(const Key('cardBelow')));
      final dayRect = tester.getRect(find.text('2026-09-24'));
      final gapAbove = dayRect.center.dy - above.bottom;
      final gapBelow = below.top - dayRect.center.dy;
      // 卡片无额外边距时日头条正好在两卡之间居中。
      expect(gapAbove, closeTo(gapBelow, 0.01));
      expect(gapAbove, closeTo(AppTokens.dayHeaderHeight / 2, 0.01));
    });
  });

  // 四页回归：账单页、账户二级页、分类流水页、预算流水页共用同一组件。
  group('p32-F1 四页回归：日头内缩 16 / 高 22 全站生效', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int accountId;
    late int foodId;
    late BudgetBrief budget;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container.read(authControllerProvider.notifier).register('p32-f1', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      final journalId = journals.currentJournalId!;
      accountId = (await container
              .read(accountsControllerProvider.notifier)
              .create(
                journalId: journalId,
                name: '现金',
                type: 'cash',
                initialBalance: 100000000,
              ))
          .id;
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

    void expectHeaderGeometry(WidgetTester tester) {
      final headers = find.byType(DayGroupHeader);
      expect(headers, findsWidgets, reason: '该页应出现共享日头条');
      for (final e in headers.evaluate()) {
        final rect = (e.renderObject! as RenderBox).localToGlobal(Offset.zero) &
            (e.renderObject! as RenderBox).size;
        expect(rect.height, closeTo(AppTokens.dayHeaderHeight, 0.5));
        final dayFinder = find.descendant(
          of: find.byWidget(e.widget),
          matching: find.byType(Text),
        );
        expect(dayFinder, findsNWidgets(2));
        final dayRect = tester.getRect(dayFinder.first);
        final totalRect = tester.getRect(dayFinder.last);
        // 页面左右各留 gapPage(8)，因此屏幕级左内缩 = 8 + 16。
        expect(dayRect.left, closeTo(AppTokens.gapPage + 16, 0.5));
        expect(totalRect.right, closeTo(420 - AppTokens.gapPage - 16, 0.5));
      }
    }

    testWidgets('账单页', (tester) async {
      await pumpPage(tester, const LedgerScreen());
      expectHeaderGeometry(tester);
    });

    testWidgets('账单页整页出图（新版日头）', (tester) async {
      await pumpPage(tester, const LedgerScreen());
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const LedgerScreen(),
          ),
        ),
        '$_outDir/p32_f1_ledger.png',
        size: const Size(420, 760),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('账户二级页', (tester) async {
      await pumpPage(tester, AccountDetailScreen(accountId: accountId));
      expectHeaderGeometry(tester);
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
      expectHeaderGeometry(tester);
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
      expectHeaderGeometry(tester);
    });
  });

  // ★ 硬性验收：产出「新版 vs 原版」并排对比图，并在图上标注五项数值。
  group('p32-F1 渲染核验 PNG（新版 vs 原版，图上标注字号/内缩/高度/留白）',
      () {
    testWidgets('并排对比图', (tester) async {
      // 先用逐像素扫描取得两版的可见留白，再写进标注文案。
      late (int, int) newGaps;
      late (int, int) oldGaps;

      // 新版隔离日头（100% 生产组件）→ 量留白。
      final newFile = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: const Scaffold(
            body: DayGroupHeader(day: '2026-09-20', totalText: '-¥35.50'),
          ),
        ),
        '$_outDir/p32_f1_new_isolated.png',
        size: const Size(420, AppTokens.dayHeaderHeight),
      );
      await tester.runAsync(() async {
        newGaps = await _inkGaps(newFile);
      });

      // 原版隔离日头（三十期 F2 实现）→ 量留白。
      final oldFile = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: Scaffold(
            backgroundColor: AppTokens.bg,
            body: _originalHeader(),
          ),
        ),
        '$_outDir/p32_f1_old_isolated.png',
        size: const Size(420, 28),
      );
      await tester.runAsync(() async {
        oldGaps = await _inkGaps(oldFile);
      });

      // ignore: avoid_print
      print('新版留白 上=${newGaps.$1} 下=${newGaps.$2}；'
          '原版留白 上=${oldGaps.$1} 下=${oldGaps.$2}');

      Widget panel({
        required String title,
        required Widget header,
        required Color band,
        required List<String> notes,
      }) =>
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                decoration: BoxDecoration(
                  color: band,
                  border: Border.all(color: AppTokens.hairline),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: header,
              ),
              const SizedBox(height: 6),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    n,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: AppTokens.textSecondary,
                    ),
                  ),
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
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '三十二期 F1 日头：新版（左）vs 原版（右）',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: panel(
                          title: '新版 p32-F1 ✓',
                          header: const DayGroupHeader(
                            day: '2026-09-20',
                            totalText: '-¥35.50',
                          ),
                          band: const Color(0x15128B6B),
                          notes: [
                            '日期字号 13（< 分类标题14.5）',
                            '金额字号 12',
                            '左右内缩 16（> 卡片边界）',
                            '日头条高度 22',
                            '可见留白 上${newGaps.$1} / 下${newGaps.$2}',
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: panel(
                          title: '原版（三十期 F2）',
                          header: _originalHeader(),
                          band: const Color(0x221B1F27),
                          notes: [
                            '日期字号 14 粗体（比分类显大）',
                            '金额字号 12',
                            '左右内缩 0（与卡片对齐）',
                            '日头条高度 28',
                            '可见留白 上${oldGaps.$1} / 下${oldGaps.$2}',
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '注：留白为离屏渲染 PNG 逐像素扫描（同宽 420）；'
                    '新版高度 22 < 原版 28，日期/金额在两卡之间纵向居中。',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.35,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        '$_outDir/p32_f1_compare.png',
        size: const Size(480, 320),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));

      // 断言：新版可见留白上下均 ≥5（不紧贴），高度确实小于原版。
      expect(newGaps.$1, greaterThanOrEqualTo(5));
      expect(newGaps.$2, greaterThanOrEqualTo(5));
      expect(AppTokens.dayHeaderHeight, lessThan(28));
    });
  });
}
