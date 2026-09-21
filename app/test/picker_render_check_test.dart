import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/theme_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/category_tree_picker_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

/// 离屏渲染核验（二十三期 F5-4）：把分类选择相关界面渲染成 PNG 供人工目视核对。
/// 本测试不产生 golden 基线（PNG 只写到 /tmp/p23_render/，不入库）。
class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

const String _outDir = '/tmp/p23_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  final captureKey = GlobalKey();
  late AppDatabase db;
  late ProviderContainer container;
  late CategoryNode foodNode;

  Future<void> seedData() async {
    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('render-user', 'pw123');
    await journals.load();
    final journalId = journals.currentJournalId!;

    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
      journalId: journalId,
      name: '饮食',
      type: 'expense',
    );
    final milkTea = await categories.create(
      journalId: journalId,
      parentId: food.id,
      name: '奶茶',
      type: 'expense',
    );
    await categories.create(
      journalId: journalId,
      parentId: milkTea.id,
      name: '蜜雪冰城',
      type: 'expense',
    );
    await categories.create(
      journalId: journalId,
      name: '交通',
      type: 'expense',
    );

    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );

    foodNode = container
        .read(categoriesControllerProvider)
        .firstWhere((n) => n.category.name == '饮食');
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Directory(_outDir).createSync(recursive: true);
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await seedData();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: captureKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(themeSeedColor('teal')),
            home: child,
          ),
        ),
      );

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// 把当前整屏内容（captureKey 对应的 RepaintBoundary）以 PNG 写到 /tmp/p23_render/。
  Future<void> capture(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_outDir/$name.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      File('$_outDir/$name.dim')
          .writeAsStringSync('$name.png ${image.width}x${image.height}');
      image.dispose();
    });
  }

  testWidgets('渲染核验：分类选择页次级层级（三列卡片 · 首张本级）', (tester) async {
    usePhone(tester);

    await tester.pumpWidget(
      wrap(
        CategoryTreePickerScreen(
          roots: [foodNode],
          title: '选择饮食下的分类',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 进入「饮食」，呈现「饮食（本级）→ 奶茶 → 新建分类」的次级选择页。
    await tester.tap(find.text('饮食').first);
    await tester.pumpAndSettle();

    expect(find.byType(CategoryTreePickerScreen), findsOneWidget);
    expect(find.text('本级'), findsOneWidget);
    expect(find.text('奶茶'), findsOneWidget);
    expect(find.text('新建分类'), findsOneWidget);

    await capture(tester, '01_picker_sublevel');

    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：记账页分类步一级网格（三列卡片）', (tester) async {
    usePhone(tester);

    await tester.pumpWidget(wrap(const QuickEntryScreen()));
    await tester.pumpAndSettle();

    // 类型步点「支出」进入分类步（一级网格）。
    await tester.tap(find.text('支出').first);
    await tester.pumpAndSettle();

    expect(find.byType(QuickEntryScreen), findsOneWidget);
    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('新建分类'), findsOneWidget);

    await capture(tester, '02_quick_entry_category_step');

    expect(tester.takeException(), isNull);
  });
}
