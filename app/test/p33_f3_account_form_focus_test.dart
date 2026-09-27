import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_form_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十三期 F3：账户表单焦点修复。
///
/// 复现到的现象（修复前）：
/// ① 新建页进入后首个输入框不聚焦、键盘不弹；
/// ④ 键盘弹出后聚焦字段可能被遮挡（未完整滚入可视区）；
/// ⑤ 三个输入框均无动作键，`next` 落到非输入控件（类型行），无法按序切换。
/// 未复现：② 点输入框不弹键盘（正常）；③ setState 导致焦点丢失（正常）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p33-f3', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  void phoneViewport(WidgetTester tester, {double height = 1400}) {
    tester.view.physicalSize = Size(800, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  EditableText editableAt(WidgetTester tester, int i) =>
      tester.widget<EditableText>(find.byType(EditableText).at(i));

  Future<void> pumpNew(WidgetTester tester) async {
    phoneViewport(tester);
    await tester.pumpWidget(wrap(const AccountFormScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('① 新建页进入即聚焦名称输入框并弹出键盘', (tester) async {
    await pumpNew(tester);

    final name = editableAt(tester, 0);
    expect(name.focusNode.hasFocus, isTrue, reason: '首个输入框应自动聚焦');
    expect(FocusManager.instance.primaryFocus, name.focusNode);
    expect(tester.testTextInput.isVisible, isTrue, reason: '键盘应弹出');
  });

  testWidgets('⑤ 三个输入框动作键：下一步/下一步/完成', (tester) async {
    await pumpNew(tester);

    expect(editableAt(tester, 0).textInputAction, TextInputAction.next);
    expect(editableAt(tester, 1).textInputAction, TextInputAction.next);
    expect(editableAt(tester, 2).textInputAction, TextInputAction.done);
  });

  testWidgets('⑤ 按「下一步」在输入框间按序切换，「完成」收起键盘', (tester) async {
    await pumpNew(tester);

    final name = editableAt(tester, 0);
    final balance = editableAt(tester, 1);
    final note = editableAt(tester, 2);

    // 名称 → 余额
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(name.focusNode.hasFocus, isFalse);
    expect(balance.focusNode.hasFocus, isTrue, reason: 'next 应落到余额而非类型行');

    // 余额 → 备注
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(balance.focusNode.hasFocus, isFalse);
    expect(note.focusNode.hasFocus, isTrue);

    // 备注「完成」→ 收起键盘
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(note.focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse, reason: '完成应收起键盘');
  });

  testWidgets('③ 连续输入（每键 setState）焦点不丢失', (tester) async {
    await pumpNew(tester);
    final name = editableAt(tester, 0);

    await tester.enterText(find.byType(TextFormField).first, '招商银行');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '招商银行储蓄卡');
    await tester.pumpAndSettle();

    expect(name.focusNode.hasFocus, isTrue, reason: '逐键重建不应丢焦点');
  });

  testWidgets('④ 键盘弹出后聚焦字段完整滚入可视区（不被遮挡）', (tester) async {
    phoneViewport(tester);
    await tester.pumpWidget(wrap(const AccountFormScreen()));
    await tester.pumpAndSettle();

    // 先聚焦备注（全高时可见），再模拟键盘弹出。
    final noteFinder = find.byType(TextFormField).last;
    await tester.tap(noteFinder);
    await tester.pumpAndSettle();
    expect(editableAt(tester, 2).focusNode.hasFocus, isTrue);

    tester.view.viewInsets = const FakeViewPadding(bottom: 700);
    await tester.pumpAndSettle();

    final visibleBottom = 1400 - 700;
    final noteRect = tester.getRect(noteFinder);
    expect(noteRect.bottom, lessThanOrEqualTo(visibleBottom),
        reason: '聚焦的备注输入框应完整位于键盘之上');
  });

  testWidgets('编辑入口：不自动聚焦（不打断改余额）', (tester) async {
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '招商银行储蓄卡',
          type: 'savings',
          initialBalance: 100000,
        );
    phoneViewport(tester);
    await tester.pumpWidget(wrap(AccountFormScreen(accountId: account.id)));
    await tester.pumpAndSettle();

    final name = editableAt(tester, 0);
    final balance = editableAt(tester, 1);
    expect(name.focusNode.hasFocus, isFalse, reason: '编辑入口不强制自动聚焦');

    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    expect(name.focusNode.hasFocus, isTrue);

    // 编辑入口同样可按「下一步」切到余额。
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(balance.focusNode.hasFocus, isTrue);
  });
}
