import 'dart:io';

import 'package:drift/drift.dart' show Value;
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
import 'package:suiyin_ledger/src/features/transactions/tx_category_picker_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_edit_screen.dart';

/// 二十五期 F5：编辑流水二级页 + 分类选择次页。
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
  late int accountId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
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
    await auth.register('edit-page', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;

    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(journalId: journalId, name: '现金', type: 'cash');
    accountId = account.id;

    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '餐饮', type: 'expense');
    await categories.create(
        journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
    await categories.create(journalId: journalId, name: '工资', type: 'income');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Category> cat(String name) async =>
      (db.select(db.categories)..where((t) => t.name.equals(name))).getSingle();

  Future<Transaction> insertTx({
    required String type,
    int? categoryId,
    int amount = 12345,
    String note = '',
  }) async {
    final now = DateTime(2026, 9, 1, 10, 30);
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: type,
            amount: amount,
            categoryId: Value(categoryId),
            datetime: now,
            note: Value(note),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<void> pumpEdit(WidgetTester tester, Transaction tx) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: TxEditScreen(tx: tx)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('编辑页类型固定：无收支切换入口，类型只读展示', (tester) async {
    final dining = await cat('餐饮');
    final tx = await insertTx(type: 'expense', categoryId: dining.id);
    await pumpEdit(tester, tx);

    expect(find.text('编辑流水'), findsOneWidget);
    // 只读类型横幅（支出 · 餐饮），不存在可切换的「收入」入口。
    expect(find.text('支出 · 餐饮'), findsOneWidget);
    expect(find.text('收入'), findsNothing);
    // 有分类行、金额、账户、日期、标签、备注。
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('账户'), findsOneWidget);
    expect(find.text('日期'), findsOneWidget);
    expect(find.text('标签（可多选）'), findsOneWidget);
    expect(find.text('备注（可选）'), findsOneWidget);
  });

  testWidgets('分类经次页选择：仅支出分类，选中回填并可清空前保存', (tester) async {
    final dining = await cat('餐饮');
    final tx = await insertTx(type: 'expense', categoryId: dining.id);
    await pumpEdit(tester, tx);

    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();

    // 次页标题标明类型，且只列支出分类（含完整路径名），不含收入分类。
    expect(find.text('选择支出分类'), findsOneWidget);
    expect(find.text('餐饮-奶茶'), findsOneWidget);
    expect(find.text('工资'), findsNothing);

    await tester.tap(find.text('餐饮-奶茶'));
    await tester.pumpAndSettle();

    expect(find.text('选择支出分类'), findsNothing);
    expect(find.text('餐饮-奶茶'), findsOneWidget, reason: '回填到编辑页分类行');
  });

  testWidgets('保存写回金额/备注/分类', (tester) async {
    final dining = await cat('餐饮');
    final tx = await insertTx(type: 'expense', categoryId: dining.id);
    await pumpEdit(tester, tx);

    await tester.enterText(find.byType(TextFormField).first, '88.50');
    // 备注是最后一个输入框。
    await tester.enterText(find.byType(TextFormField).last, '午饭');
    await tester.tap(find.text('餐饮'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮-奶茶'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final updated =
        await (db.select(db.transactions)..where((t) => t.id.equals(tx.id)))
            .getSingle();
    expect(updated.amount, 8850);
    expect(updated.note, '午饭');
    expect(updated.categoryId, (await cat('奶茶')).id);
  });

  testWidgets('收入流水：横幅无分类切换，次页只列收入分类', (tester) async {
    final salary = await cat('工资');
    final tx = await insertTx(type: 'income', categoryId: salary.id);
    await pumpEdit(tester, tx);

    expect(find.text('收入 · 工资'), findsOneWidget);
    expect(find.text('支出'), findsNothing);

    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();
    expect(find.text('选择收入分类'), findsOneWidget);
    expect(find.text('工资'), findsWidgets);
    expect(find.text('餐饮-奶茶'), findsNothing);
  });

  testWidgets('转账流水：不显示分类项（保持既有处理）', (tester) async {
    final tx = await insertTx(type: 'transfer_out');
    await pumpEdit(tester, tx);

    expect(find.text('转账'), findsWidgets);
    expect(find.text('分类'), findsNothing);
    // 转出账户标签仍在。
    expect(find.text('转出账户'), findsOneWidget);
  });

  testWidgets('分类选择次页：只显示该类型分类并标明类型', (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: TxCategoryPickerScreen(type: 'expense'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('选择支出分类'), findsOneWidget);
    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('餐饮-奶茶'), findsOneWidget);
    expect(find.text('工资'), findsNothing);
  });

  testWidgets('标签：已有标签预选，可再选并保存', (tester) async {
    final tagController = container.read(tagsControllerProvider.notifier);
    final t1 = await tagController.create('旧标签');
    final t2 = await tagController.create('新标签');
    final dining = await cat('餐饮');
    final now = DateTime(2026, 9, 1, 10, 30);
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 100,
            categoryId: Value(dining.id),
            datetime: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.txTags).insert(
          TxTagsCompanion.insert(txId: id, tagId: t1.id),
        );
    final tx =
        (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();

    await pumpEdit(tester, await tx);

    await tester.tap(find.text('新标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final refs =
        await (db.select(db.txTags)..where((t) => t.txId.equals(id))).get();
    expect(refs.map((r) => r.tagId).toSet(), {t1.id, t2.id});
  });
}
