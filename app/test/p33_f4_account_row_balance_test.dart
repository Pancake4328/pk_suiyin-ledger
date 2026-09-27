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
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/account_balance_text.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十三期 F4：记一笔账户行右侧显示余额（含转账两行；未选不显示）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p33-f4', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.create(
      journalId: journalId,
      name: '招商银行',
      type: 'savings',
      initialBalance: 100000,
    );
    await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      initialBalance: 20030,
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(Colors.teal),
          home: child,
        ),
      );

  Future<void> pumpEntry(WidgetTester tester, String type) async {
    tester.view.physicalSize = const Size(420, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(QuickEntryScreen(initialType: type)));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String rowLabel, String account) async {
    await tester.tap(find.text(rowLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(account));
    await tester.pumpAndSettle();
  }

  List<AccountBalanceText> balances(WidgetTester tester) => tester
      .widgetList<AccountBalanceText>(find.byType(AccountBalanceText))
      .toList();

  testWidgets('未选账户：账户行不显示余额（留空，不显示 ¥0.00）', (tester) async {
    await pumpEntry(tester, 'adjust');
    expect(find.text('请选择'), findsWidgets);
    expect(find.byType(AccountBalanceText), findsNothing);
  });

  testWidgets('选中账户：账户行右侧显示该账户余额；切换后同步更新', (tester) async {
    await pumpEntry(tester, 'adjust');

    await pick(tester, '账户', '招商银行');
    expect(balances(tester), hasLength(1));
    expect(balances(tester).single.balanceFen, 100000);

    // 切换到另一账户 → 余额同步。
    await pick(tester, '账户', '现金');
    expect(balances(tester), hasLength(1));
    expect(balances(tester).single.balanceFen, 20030);
  });

  testWidgets('转账：转出/转入两行各自显示对应账户余额', (tester) async {
    tester.view.physicalSize = const Size(420, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const QuickEntryScreen(initialType: 'transfer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('转账'));
    await tester.pumpAndSettle();

    await pick(tester, '转出账户', '招商银行');
    await pick(tester, '转入账户', '现金');

    final list = balances(tester);
    expect(list, hasLength(2));
    expect(list[0].balanceFen, 100000, reason: '转出账户余额');
    expect(list[1].balanceFen, 20030, reason: '转入账户余额');
  });
}
