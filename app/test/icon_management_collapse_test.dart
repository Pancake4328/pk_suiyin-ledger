import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/icon_management_screen.dart';

/// 二十四期 F5-3：图标管理分类栏折叠/展开与图标编辑入口回归。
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
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('icon-collapse', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;

    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '饮食', type: 'expense');
    final milkTea = await categories.create(
        journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
    await categories.create(
        journalId: journalId,
        parentId: milkTea.id,
        name: '蜜雪冰城',
        type: 'expense');
    await categories.create(
        journalId: journalId, name: '交通', type: 'expense');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1400);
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

  testWidgets('默认全折叠：只显示一级分类', (tester) async {
    await pumpScreen(tester);

    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('饮食-奶茶'), findsNothing);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsNothing);
  });

  testWidgets('点箭头展开子级、再点收起；孙级需父级展开后才出现', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('展开子分类'));
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶'), findsOneWidget);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsNothing,
        reason: '二级未展开时三级不出现');

    // 展开二级 → 出现孙级。
    final expandButtons = find.byTooltip('展开子分类');
    await tester.tap(expandButtons.last);
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);

    // 点行首箭头收起一级（此时其行首为「折叠子分类」）。
    await tester.tap(find.byTooltip('折叠子分类').first);
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶'), findsNothing);
  });

  testWidgets('点整行（有子级）切换展开/折叠，不误开改图标', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('饮食'));
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶'), findsOneWidget);
    expect(find.textContaining('的图标'), findsNothing, reason: '点行是展开而非改图标');

    await tester.tap(find.text('饮食'));
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶'), findsNothing);
  });

  testWidgets('叶子点击即改图标（弹出选择器）', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('交通'));
    await tester.pumpAndSettle();
    expect(find.text('选择「交通」的图标'), findsOneWidget);
    await dismissSheet(tester);
  });

  testWidgets('有子级行的「更改图标」按钮仍可改图标', (tester) async {
    await pumpScreen(tester);

    // 二十六期 F4：所有行都有调色板按钮（饮食父 + 交通叶子）。
    expect(find.byTooltip('更改图标'), findsNWidgets(2));
    // 第一行为「饮食」父级行。
    await tester.tap(find.byTooltip('更改图标').first);
    await tester.pumpAndSettle();
    expect(find.text('选择「饮食」的图标'), findsOneWidget);
    await dismissSheet(tester);
  });

  testWidgets('切换「分类/账户」标签会重置展开状态', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('饮食'));
    await tester.pumpAndSettle();
    expect(find.text('饮食-奶茶'), findsOneWidget);

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();

    expect(find.text('饮食-奶茶'), findsNothing, reason: '切标签后回到默认全折叠');
  });
}
