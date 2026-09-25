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
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/quick_entry_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 二十九期 F7 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p29_render';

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
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final auth = container.read(authControllerProvider.notifier);
    final journals = container.read(journalsControllerProvider.notifier);
    await auth.register('p29-f7-render', 'pw123');
    await journals.load();
    await container
        .read(accountsControllerProvider.notifier)
        .create(
          journalId: journals.currentJournalId!,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> renderCard(WidgetTester tester, String name, bool enabled) async {
    final file = await renderToPng(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          // adjust 直达表单步，便于直接核验「设为周期记账」卡片。
          child: const QuickEntryScreen(initialType: 'adjust'),
        ),
      ),
      '$_outDir/$name',
      size: const Size(400, 780),
      // 滚到「设为周期记账」卡片再截图。
      afterPump: () async {
        await tester.ensureVisible(find.text('设为周期记账'));
        await tester.pumpAndSettle();
        if (enabled) {
          await tester.tap(find.text('设为周期记账'));
          await tester.pumpAndSettle();
          // 让「设为周期记账」卡片（开关 + 内嵌子卡片）进入视野再截图。
          await tester.ensureVisible(find.text('设为周期记账'));
          await tester.pumpAndSettle();
        }
      },
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  }

  testWidgets('渲染核验：周期开关关闭态（卡片内无多余内容）', (tester) async {
    await renderCard(tester, 'p29_f7_recurrence_off.png', false);
  });

  testWidgets('渲染核验：周期开关开启态（内嵌周期设置子卡片）', (tester) async {
    await renderCard(tester, 'p29_f7_recurrence_on.png', true);
  });
}
