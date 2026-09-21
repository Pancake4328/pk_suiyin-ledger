import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

/// 二十三期 F4-3：`CategoryEditDialog` 的「新建按预置类型 / 编辑以原分类类型为准」回归。
void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
  });

  tearDown(() {
    container.dispose();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  testWidgets('【1】新建 initialType=income → 「收入」被预选', (tester) async {
    final controller = container.read(categoriesControllerProvider.notifier);
    await tester.pumpWidget(wrap(
      CategoryEditDialog(controller: controller, initialType: 'income'),
    ));
    await tester.pumpAndSettle();

    final tabs = tester.widget<PillTabs>(find.byType(PillTabs));
    expect(tabs.selectedIndex, 1, reason: 'items=[支出, 收入]，收入在下标 1');
    expect(find.text('收入'), findsOneWidget);
  });

  testWidgets('【2】新建 initialType=expense → 「支出」被预选', (tester) async {
    final controller = container.read(categoriesControllerProvider.notifier);
    await tester.pumpWidget(wrap(
      CategoryEditDialog(controller: controller, initialType: 'expense'),
    ));
    await tester.pumpAndSettle();

    final tabs = tester.widget<PillTabs>(find.byType(PillTabs));
    expect(tabs.selectedIndex, 0, reason: 'items=[支出, 收入]，支出在下标 0');
    expect(find.text('支出'), findsOneWidget);
  });

  test('【3】编辑态以原分类类型为准，initialType 被忽略', () {
    final incomeCategory = const Category(
      id: 1,
      journalId: 1,
      name: '工资',
      icon: '💰',
      sort: 0,
      type: 'income',
    );

    expect(
      CategoryEditDialog.resolveInitialType(
        category: incomeCategory,
        initialType: 'expense',
      ),
      'income',
      reason: '编辑优先：原分类 type 覆盖预置 initialType',
    );
  });
}
