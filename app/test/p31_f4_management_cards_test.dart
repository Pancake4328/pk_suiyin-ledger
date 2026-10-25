import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_management_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_management_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/tags/tags_management_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

import 'support/render_helper.dart';

/// 三十一期 F4 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p31_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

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
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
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
    await container
        .read(authControllerProvider.notifier)
        .register('p31-f4', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget home) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: home,
        ),
      );

  Future<void> pump(WidgetTester tester, Widget home,
      {Size size = const Size(420, 1200)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(home));
    await tester.pumpAndSettle();
  }

  /// 拖拽可重排元素（[ReorderableDragStartListener] 即时启动）。
  Future<void> dragHandle(WidgetTester tester, Finder handle, Offset by) async {
    await tester.timedDrag(handle, by, const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  // ── 预算管理：每条预算一张卡片（D7=A） ──
  group('p31-F4 预算管理卡片化', () {
    testWidgets('整体/分类预算各为一张 SectionCard；仅分类预算有拖拽手柄',
        (tester) async {
      final budgets = container.read(budgetsControllerProvider.notifier);
      final cA = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: 'AAA', type: 'expense');
      final cB = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: 'BBB', type: 'expense');
      await budgets.create(
          journalId: journalId, period: BudgetPeriod.month, amount: 100000);
      await budgets.create(
          journalId: journalId,
          categoryIds: [cA.id],
          period: BudgetPeriod.month,
          amount: 10000);
      await budgets.create(
          journalId: journalId,
          categoryIds: [cB.id],
          period: BudgetPeriod.month,
          amount: 20000);
      await budgets.load();

      await pump(tester, const BudgetsManagementScreen());

      expect(find.text('整体预算'), findsOneWidget);
      expect(find.text('分类预算 · 月'), findsOneWidget);
      // 三条预算各一张卡片。
      expect(find.byType(SectionCard), findsNWidgets(3));
      // 只有两条分类预算有拖拽手柄。
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
      expect(find.text('账本整体'), findsOneWidget);
    });

    testWidgets('分类预算拖拽排序后顺序更新（既有交互不退化）', (tester) async {
      final budgets = container.read(budgetsControllerProvider.notifier);
      final cA = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: 'AAA', type: 'expense');
      final cB = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: 'BBB', type: 'expense');
      await budgets.create(
          journalId: journalId,
          categoryIds: [cA.id],
          period: BudgetPeriod.month,
          amount: 10000);
      await budgets.create(
          journalId: journalId,
          categoryIds: [cB.id],
          period: BudgetPeriod.month,
          amount: 20000);
      await budgets.load();
      final before = BudgetsController.orderedForDisplay(budgets.state)
          .where((b) => !b.isOverall)
          .map((b) => b.categoryName)
          .toList();
      expect(before, ['AAA', 'BBB']);

      await pump(tester, const BudgetsManagementScreen());

      final aRow = find.ancestor(
        of: find.text('AAA'),
        matching: find.byType(SoftListTile),
      );
      final handle =
          find.descendant(of: aRow, matching: find.byIcon(Icons.drag_handle));
      await dragHandle(tester, handle, const Offset(0, 100));

      final after = BudgetsController.orderedForDisplay(budgets.state)
          .where((b) => !b.isOverall)
          .map((b) => b.categoryName)
          .toList();
      expect(after, ['BBB', 'AAA'], reason: '拖拽后顺序应更新');
    });
  });

  // ── 分类管理：分组圆角容器 + 拖拽不退化（D8=A） ──
  group('p31-F4 分类管理容器化', () {
    testWidgets('分类行收进 SoftGroupCard；新建入口仍在上方', (tester) async {
      final categories =
          container.read(categoriesControllerProvider.notifier);
      await categories.create(
          journalId: journalId, name: '饮食', type: 'expense');
      await categories.create(
          journalId: journalId, name: '交通', type: 'expense');

      await pump(tester, const Scaffold(body: CategoriesManagementScreen()));

      final group = find.byType(SoftGroupCard);
      expect(group, findsWidgets);
      // 分类行收进分组卡片（最后一个 SoftGroupCard = 分类行分组）。
      final rowsGroup = find.byType(SoftGroupCard).last;
      expect(
        find.descendant(of: rowsGroup, matching: find.byType(SoftListTile)),
        findsNWidgets(2),
        reason: '两条分类行都在分组卡片内',
      );
      final foodRow = find.ancestor(
        of: find.text('饮食（支出）'),
        matching: find.byType(SoftListTile),
      );
      expect(foodRow, findsOneWidget);
      // 新建入口在首条分类之上。
      expect(
        tester.getTopLeft(find.text('新建分类')).dy,
        lessThan(tester.getTopLeft(find.text('饮食（支出）')).dy),
      );
    });

    testWidgets('同级分类拖拽排序更新（既有交互不退化）', (tester) async {
      final categories =
          container.read(categoriesControllerProvider.notifier);
      await categories.create(
          journalId: journalId, name: 'AAA', type: 'expense');
      await categories.create(
          journalId: journalId, name: 'BBB', type: 'expense');

      await pump(tester, const Scaffold(body: CategoriesManagementScreen()));

      final aRow = find.ancestor(
        of: find.text('AAA（支出）'),
        matching: find.byType(SoftListTile),
      );
      final handle =
          find.descendant(of: aRow, matching: find.byIcon(Icons.drag_handle));
      await dragHandle(tester, handle, const Offset(0, 90));

      final names = container
          .read(categoriesControllerProvider)
          .where((n) => n.category.type == 'expense')
          .map((n) => n.category.name)
          .toList();
      expect(names, ['BBB', 'AAA'], reason: '拖拽后同级顺序应更新');
    });
  });

  // ── 标签管理：分组圆角容器 + 拖拽不退化（D8=A） ──
  group('p31-F4 标签管理容器化', () {
    testWidgets('标签行收进 SoftGroupCard 且可拖拽排序', (tester) async {
      final tags = container.read(tagsControllerProvider.notifier);
      await tags.create('生活', color: '#C0654F');
      await tags.create('工作', color: '#5B7FC7');

      await pump(tester, const Scaffold(body: TagsManagementScreen()));

      expect(find.byType(SoftGroupCard), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(SoftGroupCard),
          matching: find.byType(SoftListTile),
        ),
        findsNWidgets(3), // 新建标签 + 两个标签
      );

      final lifeRow = find.ancestor(
        of: find.text('生活'),
        matching: find.byType(SoftListTile),
      );
      final handle =
          find.descendant(of: lifeRow, matching: find.byIcon(Icons.drag_handle));
      await dragHandle(tester, handle, const Offset(0, 80));

      final order = tags.state.map((t) => t.name).toList();
      expect(order, ['工作', '生活'], reason: '拖拽后标签顺序应更新');
    });
  });

  // ── 账户管理：已为分组圆角容器（D8=A，保持） ──
  testWidgets('账户管理已是分组圆角容器（无需改动）', (tester) async {
    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.create(
        journalId: journalId, name: '钱包', type: 'cash', initialBalance: 100);
    await accounts.create(
        journalId: journalId, name: '招行', type: 'savings', initialBalance: 200);

    await pump(tester, const AccountsManagementScreen());
    expect(find.byType(SoftGroupCard), findsNWidgets(2));
    expect(find.text('钱包'), findsOneWidget);
    expect(find.text('招行'), findsOneWidget);
  });

  // ── 渲染核验 ──
  group('p31-F4 渲染核验 PNG（中文可读）', () {
    testWidgets('预算管理卡片化出图', (tester) async {
      final budgets = container.read(budgetsControllerProvider.notifier);
      final cA = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: '餐饮', type: 'expense');
      final cB = await container
          .read(categoriesControllerProvider.notifier)
          .create(journalId: journalId, name: '交通', type: 'expense');
      await budgets.create(
          journalId: journalId, period: BudgetPeriod.month, amount: 300000);
      await budgets.create(
          journalId: journalId,
          categoryIds: [cA.id],
          period: BudgetPeriod.month,
          amount: 100000);
      await budgets.create(
          journalId: journalId,
          categoryIds: [cB.id],
          period: BudgetPeriod.month,
          amount: 50000);
      await budgets.load();

      final file = await renderToPng(
        tester,
        wrap(const BudgetsManagementScreen()),
        '$_outDir/p31_f4_budgets.png',
        size: const Size(420, 640),
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('分类管理容器化出图', (tester) async {
      final categories =
          container.read(categoriesControllerProvider.notifier);
      final food = await categories.create(
          journalId: journalId, name: '餐饮', type: 'expense',
          icon: 'material:restaurant');
      await categories.create(
          journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
      await categories.create(
          journalId: journalId, name: '交通', type: 'expense',
          icon: 'material:directions_bus');

      final file = await renderToPng(
        tester,
        wrap(const Scaffold(body: SafeArea(child: CategoriesManagementScreen()))),
        '$_outDir/p31_f4_categories.png',
        size: const Size(420, 640),
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('标签管理容器化出图', (tester) async {
      final tags = container.read(tagsControllerProvider.notifier);
      await tags.create('生活', color: '#C0654F');
      await tags.create('工作', color: '#5B7FC7');
      await tags.create('旅行', color: '#3E9C6D');

      final file = await renderToPng(
        tester,
        wrap(const Scaffold(body: SafeArea(child: TagsManagementScreen()))),
        '$_outDir/p31_f4_tags.png',
        size: const Size(420, 520),
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('账户管理（已符合）出图', (tester) async {
      final accounts = container.read(accountsControllerProvider.notifier);
      await accounts.create(
          journalId: journalId, name: '现金', type: 'cash', initialBalance: 10000);
      await accounts.create(
          journalId: journalId,
          name: '招商银行储蓄卡',
          type: 'savings',
          initialBalance: 200000);

      final file = await renderToPng(
        tester,
        wrap(const AccountsManagementScreen()),
        '$_outDir/p31_f4_accounts.png',
        size: const Size(420, 480),
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
