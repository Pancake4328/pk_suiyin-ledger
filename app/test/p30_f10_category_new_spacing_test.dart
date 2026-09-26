import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_management_screen.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

import 'support/render_helper.dart';

/// 三十期 F10 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p30_render';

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
  late CategoriesController categories;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p30-f10', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    categories = container.read(categoriesControllerProvider.notifier);
    await categories.create(
      journalId: journals.currentJournalId!,
      name: '饮食',
      type: 'expense',
      icon: 'material:restaurant',
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: SafeArea(child: child))),
      );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const CategoriesManagementScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('F10 → p32-F3：新建入口在顶部，与首条分类为卡片间标准间距 14',
      (tester) async {
    await pump(tester);

    final newCard = find.ancestor(
      of: find.text('新建分类'),
      matching: find.byType(SoftGroupCard),
    );
    expect(newCard, findsOneWidget);
    // 三十二期 F3：恢复 SoftGroupCard 默认卡片间标准间距，不再紧贴。
    expect(
      tester.widget<SoftGroupCard>(newCard).margin,
      const EdgeInsets.only(bottom: AppTokens.gapSection),
    );

    final firstTile = find.byWidgetPredicate(
      (w) => w is SoftListTile && w.title.startsWith('饮食'),
    );
    expect(firstTile, findsOneWidget);
    final newTile = find.ancestor(
      of: find.text('新建分类'),
      matching: find.byType(SoftListTile),
    );
    expect(newTile, findsOneWidget);

    final newRect = tester.getRect(newCard);
    final firstRect = tester.getRect(firstTile);
    // 新建入口仍在首条分类之前。
    expect(newRect.top, lessThan(firstRect.top));

    // 两行文字的纵向间距 = 新卡内边距4 + 卡片间标准间距14 + 列表卡内边距4 = 22。
    final rowGap =
        tester.getRect(firstTile).top - tester.getRect(newTile).bottom;
    expect(rowGap, closeTo(4 + AppTokens.gapSection + 4, 1.0));
    expect(rowGap, greaterThan(12), reason: '不再紧贴（旧 F10 口径为 4px）');
  });

  testWidgets('F10：空态仍显示新建入口与「暂无分类」', (tester) async {
    await pump(tester);
    // 切到「收入」（无分类）→ 空态。
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();

    expect(find.text('新建分类'), findsOneWidget);
    expect(find.text('暂无分类'), findsOneWidget);
  });

  testWidgets('F10 渲染核验：新建入口紧邻首条分类（中文可读）', (tester) async {
    final file = await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: const Scaffold(
            body: SafeArea(child: CategoriesManagementScreen()),
          ),
        ),
      ),
      '$_outDir/p30_f10_category_new_spacing.png',
      size: const Size(420, 420),
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
  });
}
