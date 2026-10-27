import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_edit_screen.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/ui/picker_row.dart';

import 'support/render_helper.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十六期 F2：预算表单的起始日/起始月选择器改为全站统一的底部圆角弹层。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    await container.read(authControllerProvider.notifier).register('f2p', 'pw');
    await container.read(journalsControllerProvider.notifier).load();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpForm(WidgetTester tester, {DateTime? reference}) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: BudgetEditScreen(referenceDate: reference)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('表单不再出现下拉输入框，改用 PickerRow', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    expect(find.byType(DropdownButtonFormField<int>), findsNothing,
        reason: '起始日/起始月不再用 DropdownButtonFormField');
    expect(find.byType(PickerRow), findsWidgets);
    expect(find.text('每月第几天'), findsOneWidget);
  });

  testWidgets('点「每月第几天」弹出底部弹层并可选 31（月末）', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    await tester.tap(find.text('每月第几天'));
    await tester.pumpAndSettle();
    // 弹层标题 + 选项
    expect(find.text('每月第几天开始'), findsOneWidget);
    expect(find.text('1 号'), findsWidgets, reason: '行内当前值 + 弹层选项都存在');
    expect(find.text('31（每月最后一天）'), findsOneWidget);
    expect(find.text('2 月取 28/29，4 月取 30'), findsOneWidget);

    await tester.tap(find.text('31（每月最后一天）'));
    await tester.pumpAndSettle();
    expect(find.text('31（月末）'), findsOneWidget, reason: '选择后回填到 PickerRow');
    expect(find.textContaining('每月 最后一天开始'), findsOneWidget,
        reason: '副标题提示同步更新');
  });

  testWidgets('季/年 粒度：起始月也走底部弹层', (tester) async {
    await pumpForm(tester, reference: DateTime(2026, 8, 1));
    await tester.tap(find.widgetWithText(ChoiceChip, '年'));
    await tester.pumpAndSettle();
    expect(find.text('起始月'), findsWidgets, reason: '行标签 + 弹层标题');
    expect(find.text('1 月'), findsOneWidget);
    await tester.tap(find.text('1 月'));
    await tester.pumpAndSettle();
    expect(find.text('起始月'), findsWidgets);
    await tester.tap(find.text('3 月').last);
    await tester.pumpAndSettle();
    expect(find.text('3 月'), findsOneWidget, reason: '回填到 PickerRow');
  });

  testWidgets('渲染核验：统一选择器风格（底部弹层打开态）', (tester) async {
    await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: const BudgetEditScreen(referenceDate: null),
      ),
      '/home/pancake/code/.tmp/render/p36_f2_picker.png',
      size: const Size(420, 900),
      dpr: 1.5,
      afterPump: () async {
        await tester.tap(find.text('每月第几天'));
        await tester.pumpAndSettle();
      },
    );
  });
}
