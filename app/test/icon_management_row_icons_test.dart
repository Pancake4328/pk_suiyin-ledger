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

/// 二十六期 F4：图标管理行图标统一（右侧调色板 / 左侧展开箭头）。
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
    await auth.register('icon-rows', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;

    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '饮食', type: 'expense');
    await categories.create(
        journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
    await categories.create(
        journalId: journalId, name: '交通', type: 'expense');

    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.create(
        journalId: journalId, name: '现金钱包', type: 'cash');
    await accounts.create(
        journalId: journalId, name: '招行卡', type: 'bank');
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

  group('分类行：右侧一律调色板，左侧箭头仅有子级', () {
    testWidgets('默认全折叠：父 + 叶子行都有调色板；仅父行有展开箭头', (tester) async {
      await pumpScreen(tester);

      // 可见行：饮食（父）+ 交通（叶子）= 2 个调色板。
      expect(find.byIcon(Icons.palette_outlined), findsNWidgets(2));
      expect(find.byTooltip('更改图标'), findsNWidgets(2));
      // 展开箭头仅父级（饮食），账户行不在此栏。
      expect(find.byTooltip('展开子分类'), findsOneWidget);
      expect(find.byTooltip('折叠子分类'), findsNothing);
    });

    testWidgets('叶子行调色板可改图标', (tester) async {
      await pumpScreen(tester);

      // 第二行为「交通」叶子行。
      await tester.tap(find.byTooltip('更改图标').last);
      await tester.pumpAndSettle();
      expect(find.text('选择「交通」的图标'), findsOneWidget);
      await dismissSheet(tester);
    });

    testWidgets('父行调色板可改图标', (tester) async {
      await pumpScreen(tester);

      // 第一行为「饮食」父级行。
      await tester.tap(find.byTooltip('更改图标').first);
      await tester.pumpAndSettle();
      expect(find.text('选择「饮食」的图标'), findsOneWidget);
      await dismissSheet(tester);
    });

    testWidgets('父行点整行 = 展开（不打开选择器）', (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text('饮食'));
      await tester.pumpAndSettle();
      expect(find.text('饮食-奶茶'), findsOneWidget);
      expect(find.textContaining('的图标'), findsNothing);
    });

    testWidgets('叶子行点整行 = 改图标', (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text('交通'));
      await tester.pumpAndSettle();
      expect(find.text('选择「交通」的图标'), findsOneWidget);
      await dismissSheet(tester);
    });
  });

  group('账户行：右侧调色板，无展开箭头', () {
    testWidgets('所有账户行都有调色板，且没有展开箭头', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.palette_outlined), findsNWidgets(2));
      expect(find.byTooltip('更改图标'), findsNWidgets(2));
      // 账户行不出现展开/折叠箭头（也不出现 chevron_right）。
      expect(find.byTooltip('展开子分类'), findsNothing);
      expect(find.byTooltip('折叠子分类'), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('账户行调色板点击可改图标', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更改图标').first);
      await tester.pumpAndSettle();
      expect(find.text('选择「现金钱包」的图标'), findsOneWidget);
      await dismissSheet(tester);
    });

    testWidgets('账户行点整行 = 改图标', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('招行卡'));
      await tester.pumpAndSettle();
      expect(find.text('选择「招行卡」的图标'), findsOneWidget);
      await dismissSheet(tester);
    });
  });

  group('展开状态重置', () {
    testWidgets('切「分类/账户」标签重置展开', (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text('饮食'));
      await tester.pumpAndSettle();
      expect(find.text('饮食-奶茶'), findsOneWidget);

      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分类'));
      await tester.pumpAndSettle();
      expect(find.text('饮食-奶茶'), findsNothing);
    });

    testWidgets('切「支出/收入」类型重置展开', (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text('饮食'));
      await tester.pumpAndSettle();
      expect(find.text('饮食-奶茶'), findsOneWidget);

      await tester.tap(find.text('收入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('支出'));
      await tester.pumpAndSettle();
      expect(find.text('饮食-奶茶'), findsNothing);
    });
  });
}
