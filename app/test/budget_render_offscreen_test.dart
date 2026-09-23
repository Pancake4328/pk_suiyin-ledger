import 'dart:io';
import 'dart:typed_data';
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
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_progress_card.dart';
import 'package:suiyin_ledger/src/features/budgets/budget_transactions_screen.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

const _shotKey = Key('p26-shot');

final _outDir = Directory('/tmp/p26_render');

/// 离屏渲染核验：把当前子树渲染成 PNG 落到 /tmp/p26_render（不进 golden 基线）。
///
/// 测试环境缺中文字体，图中文字为方框；该图用于核对布局几何。
Future<File> _capturePng(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  late Uint8List bytes;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    bytes = data!.buffer.asUint8List();
  });
  _outDir.createSync(recursive: true);
  final file = File('${_outDir.path}/$name.png');
  file.writeAsBytesSync(bytes);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late CategoriesController categories;
  late TransactionsController transactions;
  late BudgetsController budgets;
  late int journalId;
  late int accountId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.budgetCategories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
    transactions = container.read(transactionsControllerProvider.notifier);
    budgets = container.read(budgetsControllerProvider.notifier);
    await auth.register('p26-render-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000000,
        );
    accountId = account.id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('预算卡片离屏渲染 PNG 无异常', (tester) async {
    tester.view.physicalSize = const Size(420, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final brief = BudgetBrief(
      id: 1,
      journalId: journalId,
      categoryIds: const [1],
      categoryName: '饮食',
      period: BudgetPeriod.month,
      amount: 100000,
      periodStart: DateTime(2026, 9, 1),
      recurring: true,
      sort: 0,
    );

    await tester.pumpWidget(
      RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 380,
                child: BudgetCard(
                  budget: brief,
                  spent: 42000,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final file = await _capturePng(tester, 'budget_card');
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });

  testWidgets('预算流水页离屏渲染 PNG 无异常', (tester) async {
    final foodId = await categories.create(
      journalId: journalId,
      name: '饮食',
      type: 'expense',
    );
    await budgets.create(
      journalId: journalId,
      categoryIds: [foodId.id],
      period: BudgetPeriod.month,
      amount: 100000,
    );
    await budgets.load();
    final brief = budgets.state.single;

    final now = DateTime.now();
    for (var day = 1; day <= 6; day++) {
      await transactions.add(
        journalId: journalId,
        accountId: accountId,
        type: 'expense',
        amount: 1000 * day,
        categoryId: foodId.id,
        datetime: DateTime(now.year, now.month, day, 12),
      );
    }
    final spent = await BudgetsController.spentThisPeriod(
      db,
      journalId: brief.journalId,
      categoryIds: brief.categoryIds,
      period: brief.period,
      periodStart: brief.periodStart,
    );

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      RepaintBoundary(
        key: _shotKey,
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BudgetTransactionsScreen(budget: brief, spent: spent),
          ),
        ),
      ),
    );

    final file = await _capturePng(tester, 'budget_transactions');
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });
}
