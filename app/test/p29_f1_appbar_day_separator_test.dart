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

  group('F1-2/F1-3 日头收窄居中', () {
    testWidgets('DayGroupHeader 收窄为内容宽度、水平居中、字号不变', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: const Scaffold(
            body: DayGroupHeader(day: '2026-09-24', totalText: '-¥35.50'),
          ),
        ),
      );

      final pill = find.descendant(
        of: find.byType(DayGroupHeader),
        matching: find.byType(Container),
      );
      expect(pill, findsOneWidget);

      final screenWidth = tester.view.physicalSize.width /
          tester.view.devicePixelRatio;
      final pillSize = tester.getSize(pill);
      final pillCenter = tester.getCenter(pill);

      // 收窄：明显窄于整屏（旧实现为满宽）。
      expect(pillSize.width, lessThan(screenWidth * 0.6));
      // 居中：窄条水平中心与屏幕中心一致。
      expect(pillCenter.dx, closeTo(screenWidth / 2, 0.5));

      // 字号不变：日期 titleSmall(14) / 合计 12。
      final dayText = tester.widget<Text>(find.text('2026-09-24'));
      final totalText = tester.widget<Text>(find.text('-¥35.50'));
      expect(dayText.style?.fontSize, 14);
      expect(totalText.style?.fontSize, 12);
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
