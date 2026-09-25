import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/time_range_selector.dart';

import 'support/render_helper.dart';

/// 二十九期 F5 渲染核验输出（刻意不用 /tmp）。
const String _png = '/home/pancake/p29_render/p29_f5_period_dropdown.png';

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
    transactions = container.read(transactionsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('p29-f5-user', 'pw123');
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
  }

  Future<void> pumpDetail(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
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

  Future<void> selectPreset(WidgetTester tester, String label) async {
    await tester.tap(find.byType(RangePresetDropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('周期下拉四档切换：统计/图表范围随之联动，旧入口无残留', (tester) async {
    await register();
    final now = DateTime.now();
    for (var day = 1; day <= now.day; day++) {
      await transactions.add(
        journalId: journalId,
        accountId: accountId,
        type: day.isEven ? 'income' : 'expense',
        amount: 100 + day,
        datetime: DateTime(now.year, now.month, day, 12),
      );
    }
    await pumpDetail(tester);

    // 新入口：右下角下拉；旧的顶部 PillTabs 入口与「本月支出/收入」文案已清理。
    expect(find.byType(RangePresetDropdown), findsOneWidget);
    expect(find.byType(RangePresetSelector), findsNothing);
    expect(find.textContaining('本月支出'), findsNothing);
    expect(find.textContaining('本月收入'), findsNothing);

    int spots() =>
        tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData.first
            .spots.length;

    // 默认「月」：按天取点（本月 1 号至今）。
    expect(spots(), now.day, reason: '默认月：按天取点');

    // 切「年」：按月取点（1 月至当前月）。
    await selectPreset(tester, '年');
    expect(spots(), now.month, reason: '年：按月取点');

    // 切「周」：按天取点（本周一至今）。
    await selectPreset(tester, '周');
    expect(spots(), now.weekday, reason: '周：周一至今天数');

    // 切「自定义」：复用既有 showDatePicker 起止日期流程。
    await selectPreset(tester, '自定义');
    expect(find.text('选择开始日期'), findsOneWidget,
        reason: '自定义应复用既有日期范围选择组件');
  });

  testWidgets('渲染核验：周期下拉展开态出图（中文/图标可见）', (tester) async {
    await register();
    final now = DateTime.now();
    for (var day = 1; day <= 12; day++) {
      await transactions.add(
        journalId: journalId,
        accountId: accountId,
        type: day.isEven ? 'income' : 'expense',
        amount: 1000 + day * 100,
        datetime: DateTime(now.year, now.month, day, 12),
      );
    }

    final file = await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: AccountDetailScreen(accountId: accountId),
        ),
      ),
      _png,
      size: const Size(400, 760),
      afterPump: () async {
        // 展开下拉，展示「周/月/年/自定义」四个选项。
        await tester.tap(find.byType(RangePresetDropdown));
        await tester.pumpAndSettle();
      },
    );

    expect(file.path, _png);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
  });
}
