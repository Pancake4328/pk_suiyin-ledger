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
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 二十九期 F4 渲染核验输出（刻意不用 /tmp）。
const String _png = '/home/pancake/p29_render/p29_f4_account_scroll.png';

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

    await auth.register('p29-f4-render', 'pw123');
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

  testWidgets('渲染核验：滚动态（卡面/折线随流水上移）出图', (tester) async {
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
        // 滚到流水区，展示「卡面/折线已随之上移」的滚动态。
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
        await tester.pumpAndSettle();
      },
    );

    expect(file.path, _png);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
  });
}
