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
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/theme_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

/// 二十四期 F4 离屏渲染核验：把「记账页分类步骤（平铺）」渲染成 PNG
/// 输出到 `/tmp/p24_render/`（不入库 golden），并断言渲染无异常 + 布局几何。
/// 说明：测试环境缺中文字体显示方框属正常，本图用于核对列数/父子相邻/无裁切。
class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

const String _outDir = '/tmp/p24_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  final captureKey = GlobalKey();
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Directory(_outDir).createSync(recursive: true);
    db = AppDatabase.forTesting();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('render-user', 'pw123');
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
    await categories.create(
        journalId: journalId, name: '购物', type: 'expense');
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

  testWidgets('渲染核验：记账页分类步一次性平铺（三列 · 父子相邻）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(const QuickEntryScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支出'));
    await tester.pumpAndSettle();

    // 全部层级一次性出现（完整路径名）。
    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('饮食-奶茶'), findsOneWidget);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('购物'), findsOneWidget);
    expect(find.text('新建分类'), findsOneWidget);

    // 几何：父 → 子 → 孙同处第一行且横向依次排开（三列）。
    final food = tester.getTopLeft(find.text('饮食'));
    final milkTea = tester.getTopLeft(find.text('饮食-奶茶'));
    final mixue = tester.getTopLeft(find.text('饮食-奶茶-蜜雪冰城'));
    final traffic = tester.getTopLeft(find.text('交通'));
    expect(milkTea.dy, food.dy);
    expect(mixue.dy, food.dy);
    expect(food.dx, lessThan(milkTea.dx));
    expect(milkTea.dx, lessThan(mixue.dx));
    expect(traffic.dy, greaterThan(food.dy), reason: '第 4 项应换行到第二行');

    // 离屏截图（PNG 只写 /tmp，不入库）。
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_outDir/01_quick_entry_flat_category.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      File('$_outDir/01_quick_entry_flat_category.dim').writeAsStringSync(
          '01_quick_entry_flat_category.png ${image.width}x${image.height}');
      image.dispose();
    });

    expect(tester.takeException(), isNull);
  });
}
