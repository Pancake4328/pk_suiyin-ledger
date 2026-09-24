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
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';

/// 二十四期 F4-2：记账页分类步骤一次性平铺（DFS + 完整路径名）
/// + 长按建子分类（受三级上限约束）。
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
    await auth.register('flat-user', 'pw123');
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

  Future<void> pumpCategoryStep(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: QuickEntryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    // 类型步 → 点「支出」进入分类步。
    await tester.tap(find.text('支出'));
    await tester.pumpAndSettle();
  }

  testWidgets('分类步平铺全部层级：完整路径名（含短横杠）', (tester) async {
    await pumpCategoryStep(tester);

    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('饮食-奶茶'), findsOneWidget);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('新建分类'), findsOneWidget);
  });

  testWidgets('DFS 相邻：子分类格紧跟父分类且同一行（不打乱）', (tester) async {
    await pumpCategoryStep(tester);

    final food = tester.getTopLeft(find.text('饮食'));
    final milkTea = tester.getTopLeft(find.text('饮食-奶茶'));
    final mixue = tester.getTopLeft(find.text('饮食-奶茶-蜜雪冰城'));
    // 同一行（y 相同）且 x 依次右移：父 → 子 → 孙。
    expect(milkTea.dy, food.dy);
    expect(mixue.dy, food.dy);
    expect(food.dx, lessThan(milkTea.dx));
    expect(milkTea.dx, lessThan(mixue.dx));
  });

  testWidgets('点击子分类：直接选中并进入表单（不再下钻）', (tester) async {
    await pumpCategoryStep(tester);

    await tester.tap(find.text('饮食-奶茶'));
    await tester.pumpAndSettle();

    // 表单步摘要显示所选分类；不再出现分类网格。
    expect(find.text('支出 · 奶茶'), findsOneWidget);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsNothing);
  });

  testWidgets('长按一级分类：弹「新建子分类」对话框且不误触发选中', (tester) async {
    await pumpCategoryStep(tester);

    await tester.longPress(find.text('饮食'));
    await tester.pumpAndSettle();

    expect(find.text('新建子分类'), findsOneWidget);
    expect(find.text('父分类：饮食'), findsOneWidget);
    // 未进入表单步（点击才会进入）。
    expect(find.text('支出 · 未选分类'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('长按第 3 级：提示「最多支持三级分类」，不弹框', (tester) async {
    await pumpCategoryStep(tester);

    await tester.longPress(find.text('饮食-奶茶-蜜雪冰城'));
    await tester.pumpAndSettle();

    expect(find.text('最多支持三级分类'), findsOneWidget);
    expect(find.text('新建子分类'), findsNothing);
  });

  testWidgets('响应式：别处新增分类后，停留在分类步也自动出现（无需重进）', (tester) async {
    await pumpCategoryStep(tester);
    expect(find.text('购物'), findsNothing);

    // 模拟用户切到设置页新增了一个分类（走同一 controller 变更数据）。
    final journalId =
        container.read(journalsControllerProvider.notifier).currentJournalId!;
    await container
        .read(categoriesControllerProvider.notifier)
        .create(journalId: journalId, name: '购物', type: 'expense');

    // 回到本页（无需重新 push / 重进）：新分类应立即可见。
    await tester.pumpAndSettle();
    expect(find.text('购物'), findsOneWidget);
  });
}
