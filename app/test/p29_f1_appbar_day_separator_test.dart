import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/day_group_header.dart';

import 'support/render_helper.dart';

/// 二十九期 F1 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p29_render';

/// 在 AppTheme 之上补齐中文字体（render_helper 已注册 CJK/Latin）。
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

  group('F1-1 顶栏垂直留白收窄', () {
    test('AppBarTheme.toolbarHeight == 44（低于默认 56）', () {
      final theme = AppTheme.light(Colors.teal);
      expect(theme.appBarTheme.toolbarHeight, 44);
      expect(theme.appBarTheme.titleTextStyle?.fontSize, 20,
          reason: '标题字号体系不变');
    });
  });

  // 三十期 F2（I5/D3）推翻了 p29 的「窄药丸居中」：日头恢复横向铺满、
  // 左日期右金额。三十二期 F1 在此基础上恢复左右内缩（16）并把日期字号
  // 调小一档（13）；此处断言随最新口径更新。
  group('F1-2/F1-3 → p30-F2 → p32-F1 日头形态（横向铺满、左日期右金额、左右内缩）',
      () {
    testWidgets('DayGroupHeader 铺满可用宽度、日期靠左、合计靠右、左右内缩 16',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: const Scaffold(
            body: DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
          ),
        ),
      );

      final screenWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final header = find.byType(DayGroupHeader);

      // 横向铺满：日头占满可用宽度（旧「窄药丸」形态已被 F2 推翻）。
      expect(tester.getSize(header).width, closeTo(screenWidth, 0.5));

      // 日期靠左、合计靠右，且两行文字上下居中对齐；左右各内缩 16
      // （相对卡片左右边界再向内一点，与 20 圆角相称）。
      final dayRect = tester.getRect(find.text('2026-09-24'));
      final totalRect = tester.getRect(find.text('-¥35.50'));
      expect(dayRect.left, closeTo(AppTokens.dayHeaderInset, 0.5));
      expect(
        totalRect.right,
        closeTo(screenWidth - AppTokens.dayHeaderInset, 0.5),
      );
      expect(
        dayRect.center.dy,
        closeTo(totalRect.center.dy, 0.5),
      );

      // 字号：日期小一档（13 < 分类标题 14.5）/ 合计 12（沿用原版比例）。
      final dayText = tester.widget<Text>(find.text('2026-09-24'));
      final totalText = tester.widget<Text>(find.text('-¥35.50'));
      expect(dayText.style?.fontSize, AppTokens.fontGroupTitle);
      expect(dayText.style!.fontSize!, lessThan(AppTokens.fontTileTitle));
      expect(totalText.style?.fontSize, AppTokens.fontTileSubtitle);
    });

    testWidgets('账单页有数据时复用共享 DayGroupHeader（无页内私有实现）',
        (tester) async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.notifier).register('p29-u', 'pw');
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
      final transactions =
          container.read(transactionsControllerProvider.notifier);
      final now = DateTime.now();
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 100,
        datetime: DateTime(now.year, now.month, now.day, 12),
      );

      tester.view.physicalSize = const Size(420, 900);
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

      expect(find.byType(DayGroupHeader), findsOneWidget);
    });
  });

  group('F1 渲染核验 PNG（中文可读）', () {
    testWidgets('顶栏出图', (tester) async {
      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: Scaffold(
            appBar: AppBar(title: const Text('资产与账户')),
            body: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('顶栏垂直留白收窄（I5 / D8）'),
            ),
          ),
        ),
        '$_outDir/p29_f1_appbar.png',
        size: const Size(420, 150),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('账单页日头隔断出图', (tester) async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.notifier).register('p29-r', 'pw');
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
      final transactions =
          container.read(transactionsControllerProvider.notifier);
      final now = DateTime.now();
      final day1 = DateTime(now.year, now.month, now.day, 12);
      final day0 = day1.subtract(const Duration(days: 1));
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3550,
        datetime: day1,
      );
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'income',
        amount: 1200,
        datetime: day0,
      );
      await container.read(categoriesControllerProvider.notifier).load();

      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const LedgerScreen(),
          ),
        ),
        '$_outDir/p29_f1_ledger_day_separator.png',
        size: const Size(420, 820),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
