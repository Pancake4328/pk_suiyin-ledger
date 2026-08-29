import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/app.dart';
import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_controller.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_providers.dart';
import 'package:bookkeeping_app/src/shared/amount_format.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
  });

  tearDown(() async {
    await db.close();
  });

  /// 注册 tester/123456 → 默认账本 + 默认分类 → 现金账户(10000分) → 记一笔 expense 1500分。
  Future<(Account, Category)> seedData() async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    final categories = container.read(categoriesControllerProvider.notifier);
    final accounts = container.read(accountsControllerProvider.notifier);
    final transactions =
        container.read(transactionsControllerProvider.notifier);

    await auth.register('tester', '123456');
    await journals.load();
    final journalId = journals.currentJournalId!;
    await categories.ensureSeeded();
    final firstExpense =
        container.read(categoriesControllerProvider).first.category;

    final account = await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      initialBalance: 10000,
    );
    await transactions.add(
      journalId: journalId,
      accountId: account.id,
      type: 'expense',
      amount: 1500,
      categoryId: firstExpense.id,
      datetime: DateTime(2026, 8, 29, 12, 0),
    );
    return (account, firstExpense);
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('主页冒烟测试（M1.5）', () {
    testWidgets('主页渲染：账户/账本名/总资产/FAB', (tester) async {
      final (_, _) = await seedData();

      await pumpApp(tester);

      expect(find.text('现金'), findsOneWidget);
      expect(find.text('默认账本'), findsOneWidget);
      expect(find.text('总资产'), findsOneWidget);
      expect(find.textContaining(formatFen(10000 - 1500)), findsWidgets);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('记一笔对话框：金额/账户/分类 → 新增流水', (tester) async {
      final (_, firstExpense) = await seedData();

      await pumpApp(tester);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('记一笔'), findsOneWidget);
      expect(find.text('金额（元）'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, '金额（元）'),
        '20',
      );
      await tester.pump();

      await tester
          .tap(find.widgetWithText(DropdownButtonFormField<int>, '账户'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('现金').last);
      await tester.pumpAndSettle();

      await tester
          .tap(find.widgetWithText(DropdownButtonFormField<int>, '分类'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(firstExpense.name).last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '确认'));
      await tester.pumpAndSettle();

      expect(find.textContaining('-¥20.00'), findsWidgets);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });
}