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
import 'package:suiyin_ledger/src/features/settings/icon_management_screen.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';

/// 二十五期 F4：图标管理分类栏「支出 / 收入」切换。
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('icon-type', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;

    final categories = container.read(categoriesControllerProvider.notifier);
    // 支出：餐饮（父）→ 奶茶（子）；交通（叶子）。
    final dining = await categories.create(
        journalId: journalId, name: '餐饮', type: 'expense');
    await categories.create(
        journalId: journalId, parentId: dining.id, name: '奶茶', type: 'expense');
    await categories.create(
        journalId: journalId, name: '交通', type: 'expense');
    // 收入：工资（父）→ 奖金（子）；利息（叶子）。
    final salary = await categories.create(
        journalId: journalId, name: '工资', type: 'income');
    await categories.create(
        journalId: journalId, parentId: salary.id, name: '奖金', type: 'income');
    await categories.create(
        journalId: journalId, name: '利息', type: 'income');

    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '现金钱包',
          type: 'cash',
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: IconManagementScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dismissSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
  }

  Future<String> iconOf(String name) async {
    final row = await (db.select(db.categories)
          ..where((t) => t.name.equals(name)))
        .getSingle();
    return row.icon;
  }

  testWidgets('默认显示支出分类，收入分类不显示', (tester) async {
    await pumpScreen(tester);

    expect(find.text('支出'), findsOneWidget);
    expect(find.text('收入'), findsOneWidget);
    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('工资'), findsNothing);
    expect(find.text('利息'), findsNothing);
  });

  testWidgets('切到收入只显示收入分类，支出消失', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();

    expect(find.text('工资'), findsOneWidget);
    expect(find.text('利息'), findsOneWidget);
    expect(find.text('餐饮'), findsNothing);
    expect(find.text('交通'), findsNothing);
  });

  testWidgets('切换类型会重置展开状态', (tester) async {
    await pumpScreen(tester);

    // 展开「餐饮」。
    await tester.tap(find.text('餐饮'));
    await tester.pumpAndSettle();
    expect(find.text('餐饮-奶茶'), findsOneWidget);

    // 切到收入再切回支出 → 回到默认全折叠。
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支出'));
    await tester.pumpAndSettle();

    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('餐饮-奶茶'), findsNothing);
  });

  testWidgets('收入叶子点击即改图标仍生效', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('利息'));
    await tester.pumpAndSettle();
    expect(find.text('选择「利息」的图标'), findsOneWidget);
    await dismissSheet(tester);
  });

  testWidgets('收入有子级行的「更改图标」按钮仍生效', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();

    // 二十六期 F4：所有行都有调色板按钮（工资父 + 利息叶子）。
    expect(find.byTooltip('更改图标'), findsNWidgets(2));
    // 第一行为「工资」父级行。
    await tester.tap(find.byTooltip('更改图标').first);
    await tester.pumpAndSettle();
    expect(find.text('选择「工资」的图标'), findsOneWidget);
    await dismissSheet(tester);
  });

  testWidgets('「恢复默认」分类栏只作用于当前类型', (tester) async {
    final categories = container.read(categoriesControllerProvider.notifier);
    // 两类都设成非默认图标，便于验证范围。
    final dining = await (db.select(db.categories)
          ..where((t) => t.name.equals('餐饮')))
        .getSingle();
    final salary = await (db.select(db.categories)
          ..where((t) => t.name.equals('工资')))
        .getSingle();
    await categories.update(dining.id, icon: 'ic_dining');
    await categories.update(salary.id, icon: 'ic_salary');
    expect(await iconOf('餐饮'), 'ic_dining');
    expect(await iconOf('工资'), 'ic_salary');

    await pumpScreen(tester); // 默认支出类型
    await tester.tap(find.byTooltip('恢复默认图标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认图标（分类）'));
    await tester.pumpAndSettle();

    expect(find.text('将把全部支出分类图标恢复为默认，是否继续？'), findsOneWidget);
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();

    expect(await iconOf('餐饮'), AppIcons.fallbackCategory.key,
        reason: '支出分类已恢复默认');
    expect(await iconOf('工资'), 'ic_salary',
        reason: '收入分类不受当前支出类型下的恢复默认影响');
  });

  testWidgets('账户栏不受影响：无收支切换按钮，账户正常显示', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();

    expect(find.text('支出'), findsNothing, reason: '账户栏不显示分类收支切换');
    expect(find.text('收入'), findsNothing);
    expect(find.text('现金钱包'), findsOneWidget);
  });
}
