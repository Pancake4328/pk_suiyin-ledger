import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_detail_screen.dart';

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
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('detail-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Future<Category> createCategory(String name, {int? parentId}) {
    return container.read(categoriesControllerProvider.notifier).create(
          journalId: journalId,
          parentId: parentId,
          name: name,
          type: 'expense',
        );
  }

  Future<TransactionBrief> buildBrief(int? categoryId) async {
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );
    final tx = await container.read(transactionsControllerProvider.notifier).add(
          journalId: journalId,
          accountId: account.id,
          type: 'expense',
          amount: 1000,
          categoryId: categoryId,
          datetime: DateTime(2026, 1, 1, 12),
        );
    return TransactionBrief.fromTransaction(tx);
  }

  Widget screen(TransactionBrief brief) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: TxDetailScreen(brief: brief)),
      );

  group('流水详情页分类名显示（二十三期 F3-3）', () {
    testWidgets('三级分类：分类行显示完整路径名 饮食-奶茶-蜜雪冰城', (tester) async {
      late TransactionBrief brief;
      await tester.runAsync(() async {
        await register();
        final l1 = await createCategory('饮食');
        final l2 = await createCategory('奶茶', parentId: l1.id);
        final l3 = await createCategory('蜜雪冰城', parentId: l2.id);
        brief = await buildBrief(l3.id);
      });

      await tester.pumpWidget(screen(brief));
      await tester.pumpAndSettle();

      expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);
    });

    testWidgets('一级分类：分类行显示单名 饮食（无拼接路径）', (tester) async {
      late TransactionBrief brief;
      await tester.runAsync(() async {
        await register();
        final l1 = await createCategory('饮食');
        brief = await buildBrief(l1.id);
      });

      await tester.pumpWidget(screen(brief));
      await tester.pumpAndSettle();

      expect(find.text('饮食'), findsOneWidget);
      expect(find.textContaining('饮食-'), findsNothing);
    });
  });
}
