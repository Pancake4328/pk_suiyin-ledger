import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/time_range_selector.dart';

import 'support/render_helper.dart';

/// 三十期 F6 渲染核验输出目录（刻意不用 /tmp）。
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

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;
  late ProviderContainer container;
  late int accountId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container.read(authControllerProvider.notifier).register('p30-f6', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    final account = await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journals.currentJournalId!,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
    accountId = account.id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: child,
        ),
      );

  Future<void> pumpDetail(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(AccountDetailScreen(accountId: accountId)));
    await tester.pumpAndSettle();
  }

  testWidgets('账户页：支出/收入档位与周期下拉纵向等高', (tester) async {
    await pumpDetail(tester);

    final pill = find.byType(PillTabs);
    final dropdown = find.byType(RangePresetDropdown);
    expect(pill, findsOneWidget);
    expect(dropdown, findsOneWidget);

    final pillSize = tester.getSize(pill);
    final dropSize = tester.getSize(dropdown);

    expect(dropSize.height, closeTo(pillSize.height, 0.5),
        reason: '两个控件纵向高度必须一致（F6 / I2）');
    // 上下边缘对齐。
    final pillRect = tester.getRect(pill);
    final dropRect = tester.getRect(dropdown);
    expect(dropRect.top, closeTo(pillRect.top, 0.5));
    expect(dropRect.bottom, closeTo(pillRect.bottom, 0.5));
    // 圆角一致（同一令牌）。
    final pillBox = tester.widget<Container>(find
        .descendant(of: pill, matching: find.byType(Container))
        .first);
    final dropBox = tester.widget<Container>(find
        .descendant(of: dropdown, matching: find.byType(Container))
        .first);
    final pillRadius =
        (pillBox.decoration! as BoxDecoration).borderRadius as BorderRadius;
    final dropRadius =
        (dropBox.decoration! as BoxDecoration).borderRadius as BorderRadius;
    expect(dropRadius.topLeft, pillRadius.topLeft);
    expect(dropRadius.topLeft.x, AppTokens.radiusControl);
  });

  testWidgets('账户页该行渲染核验出图（中文可读）', (tester) async {
    final file = await renderToPng(
      tester,
      wrap(AccountDetailScreen(accountId: accountId)),
      '$_outDir/p30_f6_account_controls.png',
      size: const Size(420, 560),
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
  });
}
