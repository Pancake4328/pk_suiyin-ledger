import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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

/// 三十三期 F4 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p33_render';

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

/// 渲染前生成卡面横条 PNG（内存图需真实数据）。
Future<Uint8List> _makeStrip(WidgetTester tester) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    const w = 400, h = 100;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(w.toDouble(), h.toDouble()),
          const [Color(0xFF0B2A4A), Color(0xFF2E6BA8)],
        ),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    bytes = data!.buffer.asUint8List();
  });
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;
  late int journalId;
  late Uint8List strip;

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
    await container
        .read(authControllerProvider.notifier)
        .register('p33-f4r', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// 生成卡面横条 PNG 并建三个账户（含卡面/无卡面/负余额）。
  Future<void> seedAccounts(WidgetTester tester) async {
    strip = await _makeStrip(tester);
    final accounts = container.read(accountsControllerProvider.notifier);
    await accounts.create(
      journalId: journalId,
      name: '招商银行储蓄卡',
      type: 'savings',
      icon: 'custom:card_savings',
      initialBalance: 1234567,
      cardFaceStrip: strip,
      cardFaceOpacity: 60,
    );
    await accounts.create(
      journalId: journalId,
      name: '微信零钱',
      type: 'wechat',
      icon: 'brand:wechat',
      initialBalance: 8800,
    );
    await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      icon: 'custom:cash',
      initialBalance: -50000,
    );
  }

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: Theme(data: _cjkTheme(AppTheme.light(Colors.teal)), child: child),
      );

  /// 预解码卡面横条内存图，避免截图时仍是空白。
  Future<void> precache(WidgetTester tester, Finder anchor) async {
    await tester.runAsync(() async {
      await precacheImage(MemoryImage(strip), tester.element(anchor));
    });
    await tester.pump();
  }

  testWidgets('渲染核验：账户行未选（无余额）', (tester) async {
    await seedAccounts(tester);
    final file = await renderToPng(
      tester,
      wrap(const QuickEntryScreen(initialType: 'adjust')),
      '$_outDir/p33_f4_row_unselected.png',
      size: const Size(420, 1400),
    );
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：账户行已选（右侧余额）', (tester) async {
    await seedAccounts(tester);
    final file = await renderToPng(
      tester,
      wrap(const QuickEntryScreen(initialType: 'adjust')),
      '$_outDir/p33_f4_row_selected.png',
      size: const Size(420, 1400),
      afterPump: () async {
        await tester.tap(find.text('账户'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('微信零钱'));
        await tester.pumpAndSettle();
      },
    );
    expect(file.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：账户选择弹层（含卡面条目 + 逐条余额）', (tester) async {
    await seedAccounts(tester);
    final file = await renderToPng(
      tester,
      wrap(const QuickEntryScreen(initialType: 'adjust')),
      '$_outDir/p33_f4_picker.png',
      size: const Size(420, 900),
      afterPump: () async {
        await tester.tap(find.text('账户'));
        await tester.pumpAndSettle();
        await precache(tester, find.text('招商银行储蓄卡'));
      },
    );
    expect(file.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('渲染核验：转账转出/转入两行各自余额', (tester) async {
    await seedAccounts(tester);
    final file = await renderToPng(
      tester,
      wrap(const QuickEntryScreen(initialType: 'transfer')),
      '$_outDir/p33_f4_transfer.png',
      size: const Size(420, 1400),
      afterPump: () async {
        await tester.tap(find.text('转账'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('转出账户'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('招商银行储蓄卡'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('转入账户'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('微信零钱'));
        await tester.pumpAndSettle();
      },
    );
    expect(file.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  });
}
