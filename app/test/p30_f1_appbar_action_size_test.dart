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
import 'package:suiyin_ledger/src/features/import_export/alipay_import_panel.dart';
import 'package:suiyin_ledger/src/features/import_export/excel_import_panel.dart';
import 'package:suiyin_ledger/src/features/import_export/import_panel.dart';
import 'package:suiyin_ledger/src/features/import_export/wechat_import_panel.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/search_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_scaffold.dart';

import 'support/render_helper.dart';

/// 三十期 F1 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p30_render';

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

  group('F1-1 共享动作按钮尺寸口径', () {
    test('可见 34 / 图标 18 / 点击区 ≥40', () {
      expect(IconBubbleButton.size, 34);
      expect(IconBubbleButton.iconSize, 18);
      expect(IconBubbleButton.minTapSize, greaterThanOrEqualTo(40));
    });

    testWidgets('AppBar 动作位：气泡 34×34 且上下各留 5，点击区 40', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: Scaffold(
            appBar: AppBar(
              title: const Text('搜索流水'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: IconBubbleButton(icon: Icons.search, onTap: () {}),
                ),
              ],
            ),
          ),
        ),
      );

      final appBarRect = tester.getRect(find.byType(AppBar));
      expect(appBarRect.height, 44, reason: '顶栏高度维持 44，不随按钮改动');

      final bubble = find.descendant(
        of: find.byType(IconBubbleButton),
        matching: find.byType(Ink),
      );
      expect(bubble, findsOneWidget);
      final bubbleRect = tester.getRect(bubble);
      expect(bubbleRect.width, IconBubbleButton.size);
      expect(bubbleRect.height, IconBubbleButton.size);

      // 与顶栏上下边框各留 5：（44 - 34）/ 2。
      expect(bubbleRect.top - appBarRect.top, closeTo(5, 0.01));
      expect(appBarRect.bottom - bubbleRect.bottom, closeTo(5, 0.01));

      // 可点性：InkWell 命中区不小于 40。
      final tap = find.descendant(
        of: find.byType(IconBubbleButton),
        matching: find.byType(InkWell),
      );
      final tapSize = tester.getSize(tap);
      expect(tapSize.width, greaterThanOrEqualTo(40));
      expect(tapSize.height, greaterThanOrEqualTo(40));

      final icon = tester.widget<Icon>(find.descendant(
        of: find.byType(IconBubbleButton),
        matching: find.byType(Icon),
      ));
      expect(icon.size, IconBubbleButton.iconSize);
    });
  });

  group('F1-2 账单页 / 搜索页动作位', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container.read(authControllerProvider.notifier).register('p30-f1', 'pw');
      await container.read(journalsControllerProvider.notifier).load();
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('账单页：唯一动作按钮为 34 的 IconBubbleButton', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(Colors.teal),
            home: const LedgerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IconBubbleButton), findsOneWidget);
      final bubble = find.descendant(
        of: find.byType(IconBubbleButton),
        matching: find.byType(Ink),
      );
      expect(tester.getSize(bubble), const Size(34, 34));
    });

    testWidgets('搜索页：唯一动作按钮为 34 的 IconBubbleButton', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(Colors.teal),
            home: const SearchScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IconBubbleButton), findsOneWidget);
      final bubble = find.descendant(
        of: find.byType(IconBubbleButton),
        matching: find.byType(Ink),
      );
      expect(tester.getSize(bubble), const Size(34, 34));
    });

    testWidgets('导入类二级页：动作位统一为 34 的 IconBubbleButton', (tester) async {
      const panels = <Widget>[
        ImportPanel(),
        WechatImportPanel(),
        AlipayImportPanel(),
        ExcelImportPanel(),
      ];
      for (final panel in panels) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(Colors.teal),
              home: panel,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IconBubbleButton), findsOneWidget,
            reason: '${panel.runtimeType} 的 AppBar 动作位应走共享组件');
        final bubble = find.descendant(
          of: find.byType(IconBubbleButton),
          matching: find.byType(Ink),
        );
        expect(tester.getSize(bubble), const Size(34, 34));
      }
    });
  });

  group('F1 渲染核验 PNG（中文可读）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container.read(authControllerProvider.notifier).register('p30-r', 'pw');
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
      final transactions =
          container.read(transactionsControllerProvider.notifier);
      final now = DateTime.now();
      await transactions.add(
        journalId: journalId,
        accountId: account.id,
        type: 'expense',
        amount: 3550,
        datetime: DateTime(now.year, now.month, now.day, 12),
      );
      await container.read(categoriesControllerProvider.notifier).load();
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('账单页顶栏出图', (tester) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const LedgerScreen(),
          ),
        ),
        '$_outDir/p30_f1_ledger_appbar.png',
        size: const Size(420, 220),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    testWidgets('搜索页顶栏出图', (tester) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const SearchScreen(),
          ),
        ),
        '$_outDir/p30_f1_search_appbar.png',
        size: const Size(420, 220),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
