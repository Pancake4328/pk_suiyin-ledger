import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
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
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/theme_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_category_picker_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_edit_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

/// 二十五期 F5 离屏渲染核验：把「编辑流水页」与「分类选择次页」渲染成 PNG
/// 输出到 `/tmp/p25_render/`（不入库 golden），并断言渲染无异常 + 布局几何。
/// 说明：测试环境缺中文字体显示方框属正常，本图用于核对字段排布/网格列数/无裁切。
class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

const String _outDir = '/tmp/p25_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  final captureKey = GlobalKey();
  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late int accountId;
  late int diningId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Directory(_outDir).createSync(recursive: true);
    db = AppDatabase.forTesting();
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

    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('render-f5', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;

    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(journalId: journalId, name: '现金钱包', type: 'cash');
    accountId = account.id;

    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
        journalId: journalId, name: '饮食', type: 'expense');
    diningId = food.id;
    final milkTea = await categories.create(
        journalId: journalId, parentId: food.id, name: '奶茶', type: 'expense');
    await categories.create(
        journalId: journalId,
        parentId: milkTea.id,
        name: '蜜雪冰城',
        type: 'expense');
    await categories.create(journalId: journalId, name: '交通', type: 'expense');
    await categories.create(journalId: journalId, name: '购物', type: 'expense');
    await categories.create(journalId: journalId, name: '工资', type: 'income');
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

  Future<void> capture(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_outDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      File('$_outDir/$name.dim')
          .writeAsStringSync('$name.png ${image.width}x${image.height}');
      image.dispose();
    });
  }

  Future<Transaction> insertExpense() async {
    final now = DateTime(2026, 9, 1, 10, 30);
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 12345,
            categoryId: Value(diningId),
            datetime: now,
            note: Value('午饭'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  }

  testWidgets('渲染核验：编辑流水页（字段排布 · 无收支切换）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tx = await insertExpense();
    await tester.pumpWidget(wrap(TxEditScreen(tx: tx)));
    await tester.pumpAndSettle();

    // 字段齐全且纵向依次排布，无重叠/裁切。
    expect(find.text('编辑流水'), findsOneWidget);
    expect(find.text('金额（元）'), findsOneWidget);
    expect(find.text('账户'), findsOneWidget);
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('标签（可多选）'), findsOneWidget);
    expect(find.text('备注（可选）'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('收入'), findsNothing, reason: '编辑页无收支切换入口');

    final amount = tester.getTopLeft(find.text('金额（元）')).dy;
    final account = tester.getTopLeft(find.text('账户')).dy;
    final category = tester.getTopLeft(find.text('分类')).dy;
    final note = tester.getTopLeft(find.text('备注（可选）')).dy;
    expect(amount, lessThan(account));
    expect(account, lessThan(category));
    expect(category, lessThan(note));

    await capture(tester, '01_tx_edit_screen');
    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：分类选择次页（三列 · 父子相邻）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(const TxCategoryPickerScreen(type: 'expense')),
    );
    await tester.pumpAndSettle();

    expect(find.text('选择支出分类'), findsOneWidget);
    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('饮食-奶茶'), findsOneWidget);
    expect(find.text('饮食-奶茶-蜜雪冰城'), findsOneWidget);
    expect(find.text('交通'), findsOneWidget);
    expect(find.text('购物'), findsOneWidget);
    expect(find.text('工资'), findsNothing);

    // 几何：父 → 子 → 孙同处第一行、横向依次排开（三列）。
    final food = tester.getTopLeft(find.text('饮食'));
    final milkTea = tester.getTopLeft(find.text('饮食-奶茶'));
    final mixue = tester.getTopLeft(find.text('饮食-奶茶-蜜雪冰城'));
    final traffic = tester.getTopLeft(find.text('交通'));
    expect(milkTea.dy, food.dy);
    expect(mixue.dy, food.dy);
    expect(food.dx, lessThan(milkTea.dx));
    expect(milkTea.dx, lessThan(mixue.dx));
    expect(traffic.dy, greaterThan(food.dy), reason: '第 4 项应换行到第二行');

    await capture(tester, '02_tx_category_picker');
    expect(tester.takeException(), isNull);
  });
}
