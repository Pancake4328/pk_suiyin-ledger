import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/ledger_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十二期 F5 渲染核验输出目录（不用 /tmp）。
const String _outDir = '/home/pancake/p32_render';

/// 精简后文案（三十二期 F5 / D8）。
const String _newHint = '未设整体预算 - 总预算为分类合计，可在预算设置中新建';
const String _oldHint = '未设整体预算——总预算为分类合计，可在预算设置中新建整体预算';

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.budgets).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p32-f5', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    final journalId = journals.currentJournalId!;
    final foodId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(
              journalId: journalId,
              name: '餐饮',
              type: 'expense',
            ))
        .id;
    // 只建分类预算（无整体预算）→ 触发该提示行。
    final budgets = container.read(budgetsControllerProvider.notifier);
    await budgets.create(
      journalId: journalId,
      categoryIds: [foodId],
      period: BudgetPeriod.month,
      amount: 100000,
    );
    await budgets.load();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> pumpCard(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: LedgerBudgetCard(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('p32-F5 预算卡提示行不换行', () {
    testWidgets('文案已去一个横杠并缩词，语义三段俱在', (tester) async {
      await pumpCard(tester, 360);

      // 旧文案不再存在。
      expect(find.text(_oldHint), findsNothing);
      final hint = find.text(_newHint);
      expect(hint, findsOneWidget);

      // 语义完整：①未设整体预算 ②总预算=分类合计 ③可在预算设置中新建。
      expect(_newHint.contains('未设整体预算'), isTrue);
      expect(_newHint.contains('总预算为分类合计'), isTrue);
      expect(_newHint.contains('可在预算设置中新建'), isTrue);
      // 双横杠已去掉（只剩单横杠/无横杠）。
      expect(_newHint.contains('——'), isFalse);

      final w = tester.widget<Text>(hint);
      expect(w.maxLines, 1, reason: '限制单行，避免换行');
      expect(w.overflow, TextOverflow.ellipsis);
    });

    testWidgets('常见机型宽度（360 / 420）单行不换行且未被截断', (tester) async {
      for (final width in const [360.0, 420.0]) {
        await pumpCard(tester, width);
        final para = tester.renderObject<RenderParagraph>(find.text(_newHint));
        expect(para.didExceedMaxLines, isFalse,
            reason: '$width 宽下不应换行/截断（实际超出）');
        // 单行高度：行数 = 1。
        expect(para.size.height, lessThan(24),
            reason: '$width 宽下应为单行（高度=${para.size.height}）');
      }
    });
  });

  group('p32-F5 渲染核验 PNG（中文可读）', () {
    testWidgets('预算卡提示单行（360 宽）', (tester) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: Scaffold(
              backgroundColor: AppTokens.bg,
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LedgerBudgetCard(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      '三十二期 F5：该提示行单行显示（360 宽，无换行）\n'
                      '新文案：$_newHint',
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        '$_outDir/p32_f5_budget_hint.png',
        size: const Size(360, 320),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
