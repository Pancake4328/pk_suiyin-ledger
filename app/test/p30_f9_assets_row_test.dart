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
import 'package:suiyin_ledger/src/features/accounts/assets_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

import 'support/render_helper.dart';

/// 三十期 F9 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p30_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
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
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p30-f9', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 100000,
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Uint8List> stripPng(WidgetTester tester) async {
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

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: child,
        ),
      );

  Future<void> pumpAssets(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const AssetsScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('F9：账户条目纵向变高（56 → 62），横向内边距保持 16', (tester) async {
    await pumpAssets(tester);
    final tiles = find.byType(SoftListTile);
    expect(tiles, findsOneWidget);
    expect(tester.getSize(tiles).height, 62,
        reason: '纵向加高后条目高 62（原 minHeight 56）');
    final tile = tester.widget<SoftListTile>(tiles);
    expect(tile.padding, const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        reason: '横向 16 不动，只加大纵向留白');
  });

  testWidgets('F9：有卡面横条 → 行背景图 + 可读遮罩；无卡面 → 默认底色',
      (tester) async {
    final strip = await stripPng(tester);
    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '招商银行储蓄卡',
          type: 'savings',
          initialBalance: 200000,
          cardFaceStrip: strip,
        );
    await pumpAssets(tester);

    // 两条账户：仅带横条者渲染背景图。
    expect(find.byType(SoftListTile), findsNWidgets(2));
    expect(find.byType(Image), findsOneWidget, reason: '只有带横条的账户有背景图');

    // 分组卡片裁圆角，横条背景不溢出卡片圆角。
    final cardContainer = tester.widget<Container>(find
        .descendant(of: find.byType(SoftGroupCard).first, matching: find.byType(Container))
        .first);
    expect(cardContainer.clipBehavior, Clip.antiAlias);
  });

  group('F9 渲染核验 PNG（中文可读）', () {
    Future<File> render(WidgetTester tester, String name, Uint8List? strip) async {
      final file = await renderToPng(
        tester,
        wrap(const AssetsScreen()),
        '$_outDir/$name',
        size: const Size(420, 640),
        afterPump: () async {
          // ListView 懒构建：先滚动到账户分组，确保条目进入视野再截图。
          await tester.scrollUntilVisible(
            find.text('招商银行储蓄卡'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          if (strip != null) {
            await tester.runAsync(() async {
              await precacheImage(
                MemoryImage(strip),
                tester.element(find.byType(AssetsScreen)),
              );
            });
            await tester.pump();
          }
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(tester.takeException(), isNull);
      return file;
    }

    testWidgets('有卡面横条背景出图', (tester) async {
      final strip = await stripPng(tester);
      await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '招商银行储蓄卡',
            type: 'savings',
            initialBalance: 200000,
            cardFaceStrip: strip,
          );
      await render(tester, 'p30_f9_assets_with_strip.png', strip);
    });

    testWidgets('无卡面默认底色出图', (tester) async {
      await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '招商银行储蓄卡',
            type: 'savings',
            initialBalance: 200000,
          );
      await render(tester, 'p30_f9_assets_no_strip.png', null);
    });
  });
}
