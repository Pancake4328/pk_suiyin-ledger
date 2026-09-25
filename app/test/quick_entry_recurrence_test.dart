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
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_editor.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence_service.dart';

/// 二十七期 F4：记一笔可「设为周期记账」（默认关；开启则本笔照常保存并建源规则，
/// 从下一期开始生成）。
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
    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('quick-recur', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
    await container
        .read(categoriesControllerProvider.notifier)
        .create(journalId: journalId, name: '饮食', type: 'expense');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpEntry(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: QuickEntryScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> fillForm(WidgetTester tester) async {
    await tapVisible(tester, find.text('支出'));
    await tapVisible(tester, find.text('饮食'));

    await tester.enterText(find.byType(TextFormField).first, '10');
    await tester.pump();

    await tapVisible(tester, find.text('请选择'));
    await tapVisible(tester, find.text('现金'));
  }

  testWidgets('开启周期：本笔照常保存 + 周期管理出现规则 + 下一期可生成', (tester) async {
    await pumpEntry(tester);
    await fillForm(tester);

    await tapVisible(tester, find.text('设为周期记账'));
    // 二十九期 F7：不再弹独立弹层，周期编辑器内嵌为子卡片。
    expect(find.text('周期设置'), findsNothing, reason: '不再是独立弹层');
    expect(find.byType(RecurrenceEditorForm), findsOneWidget);

    expect(find.textContaining('下次生成：'), findsOneWidget);

    await tapVisible(tester, find.text('保存'));

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1), reason: '本笔照常保存');
    final rec = Recurrence.fromJson(txs.single.recurrence);
    expect(rec, isNotNull);
    expect(rec!.sid, isNull, reason: '该笔为源规则');
    expect(rec.freq, 'monthly');

    final rules = await RecurrenceService(db).listRules();
    expect(rules, hasLength(1), reason: '设置 → 周期管理 可见');

    // 从下一期开始：以本笔日期为 now 尚无到期期次；以 nextDate 为 now 生成 1 条。
    final next = RecurrenceService.nextDate(rec, txs.single.datetime);
    late RuleGenerateOutcome outcome;
    await tester.runAsync(() async {
      outcome = await RecurrenceService(db).generateForRule(
        txs.single.id,
        now: next,
      );
    });
    expect(outcome.generated, 1);
    final after = await db.select(db.transactions).get();
    expect(after, hasLength(2));
    expect(after.any((t) => t.datetime == next), isTrue);
  });

  testWidgets('关闭开关：行为与现在完全一致（不写规则）', (tester) async {
    await pumpEntry(tester);
    await fillForm(tester);

    await tapVisible(tester, find.text('保存'));

    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(1));
    expect(txs.single.recurrence, isNull);
    expect(await RecurrenceService(db).listRules(), isEmpty);
  });

  testWidgets('开启后周期字段非法：明确提示且不保存（校验与设置页一致）', (tester) async {
    await pumpEntry(tester);
    await fillForm(tester);

    await tapVisible(tester, find.text('设为周期记账'));

    // 清空「每月第几天」→ 非法，保存被拦截（复用共享编辑器校验）。
    final dayField = find.descendant(
      of: find.byType(RecurrenceEditorForm),
      matching: find.byType(TextField),
    );
    expect(dayField, findsOneWidget);
    await tester.enterText(dayField, '');
    await tester.pump();

    await tapVisible(tester, find.text('保存'));

    expect(find.text('请输入有效的日期'), findsOneWidget);
    expect(await db.select(db.transactions).get(), isEmpty);
  });
}
