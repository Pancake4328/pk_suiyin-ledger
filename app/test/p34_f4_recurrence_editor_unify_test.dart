import 'dart:convert';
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
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_editor.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_detail_screen.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十四期 F4：详情页「设为周期」改为共用 [showRecurrenceEditor]（与设置页 / 记一笔同源）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int categoryId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('p34-f4', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accountId = (await container
            .read(accountsControllerProvider.notifier)
            .create(
              journalId: journalId,
              name: '现金',
              type: 'cash',
              initialBalance: 100000000,
            ))
        .id;
    categoryId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(journalId: journalId, name: '房租', type: 'expense'))
        .id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<TransactionBrief> insertTx({Recurrence? rec}) async {
    final now = DateTime.now();
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 2000,
            categoryId: Value(categoryId),
            datetime: DateTime(now.year, now.month, now.day, 9),
            note: const Value('伙食'),
            recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
    final tx = await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
    return TransactionBrief.fromTransaction(tx);
  }

  Future<Recurrence?> storedRecurrence(int txId) async {
    final row = await (db.select(db.transactions)..where((t) => t.id.equals(txId))).getSingle();
    return Recurrence.fromJson(row.recurrence);
  }

  Widget screen(TransactionBrief brief) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: TxDetailScreen(brief: brief)),
      );

  testWidgets('点「设为周期」弹出共享编辑器（不再自建两步对话框）', (tester) async {
    final brief = await insertTx();
    await tester.pumpWidget(screen(brief));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设为周期'));
    await tester.pumpAndSettle();

    expect(find.byType(RecurrenceEditorForm), findsOneWidget, reason: '应复用共享编辑器');
    expect(find.byType(SimpleDialog), findsNothing, reason: '旧的 SimpleDialog 两步流程应已删除');
    // 共享编辑器三件套：频次芯片 + 日期输入 + 自动生成开关。
    expect(find.widgetWithText(ChoiceChip, '每天'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '每月'), findsOneWidget);
    expect(find.text('自动生成'), findsOneWidget);
  });

  testWidgets('选择每周 + 星期几后保存，规则正确落库', (tester) async {
    final brief = await insertTx();
    await tester.pumpWidget(screen(brief));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设为周期'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '每周'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    final rec = await storedRecurrence(brief.id);
    expect(rec, isNotNull);
    expect(rec!.freq, 'weekly');
    expect(rec.day, 3);
    expect(rec.auto, isTrue);
    expect(find.text('已设为周期'), findsOneWidget);
  });

  testWidgets('已有规则再次打开为「修改周期」且预填原值', (tester) async {
    final brief = await insertTx(rec: const Recurrence(freq: 'weekly', day: 5));
    await tester.pumpWidget(screen(brief));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设为周期'));
    await tester.pumpAndSettle();

    expect(find.text('修改周期'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, '5', reason: '应预填既有星期几');

    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    final rec = await storedRecurrence(brief.id);
    expect(rec!.freq, 'weekly');
    expect(rec.day, 2);
    expect(find.text('周期已更新'), findsOneWidget);
  });

  testWidgets('非法日期被共享校验拦下：提示且不落库', (tester) async {
    final brief = await insertTx();
    await tester.pumpWidget(screen(brief));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设为周期'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '每月'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '40');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.text('请输入有效的日期'), findsOneWidget);
    expect(find.byType(RecurrenceEditorForm), findsOneWidget, reason: '对话框应保持打开');
    expect(await storedRecurrence(brief.id), isNull);
  });

  test('源扫描：详情页不再自建周期对话框，三处入口共用共享编辑器', () {
    final root = File('pubspec.yaml').existsSync() ? '.' : 'app';
    final detail = File('$root/lib/src/features/transactions/tx_detail_screen.dart').readAsStringSync();
    expect(detail.contains('showRecurrenceEditor('), isTrue);
    expect(detail.contains('SimpleDialog'), isFalse, reason: '旧的两步对话框应已删除');

    for (final path in [
      'lib/src/features/transactions/quick_entry_screen.dart',
      'lib/src/features/settings/recurrence_management_screen.dart',
    ]) {
      final src = File('$root/$path').readAsStringSync();
      expect(
        src.contains('showRecurrenceEditor(') || src.contains('RecurrenceEditorForm('),
        isTrue,
        reason: '$path 应复用共享周期编辑器',
      );
    }
  });
}
