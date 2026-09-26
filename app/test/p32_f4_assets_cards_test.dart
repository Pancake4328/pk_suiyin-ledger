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
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/account_form_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/assets_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/account_card_row.dart';
import 'package:suiyin_ledger/src/shared/ui/account_face_strip.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';

import 'support/render_helper.dart';

/// 三十二期 F4 渲染核验输出目录（不用 /tmp）。
const String _outDir = '/home/pancake/p32_render';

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
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p32-f4', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Uint8List> makeStrip(WidgetTester tester, List<Color> colors) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      const int w = 800, h = 200;
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(w.toDouble(), h.toDouble()),
            colors,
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

  Future<void> createAccount(
    String name,
    String type, {
    Uint8List? strip,
    int? opacity,
  }) async {
    final ctrl = container.read(accountsControllerProvider.notifier);
    await ctrl.create(
      journalId: journalId,
      name: name,
      type: type,
      initialBalance: 123400,
      cardFaceStrip: strip,
      cardFaceOpacity: opacity,
    );
    await ctrl.load();
  }

  Widget wrap(Widget home) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: home,
        ),
      );

  Future<void> pumpAssets(WidgetTester tester,
      {Size size = const Size(420, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const AssetsScreen()));
    await tester.pumpAndSettle();
  }

  group('p32-F4 资产页每账户一张卡片', () {
    testWidgets('每账户一张独立卡片、卡面铺满整卡、卡间为标准间距', (tester) async {
      final strip = await makeStrip(tester, const [
        Color(0xFFEAF2FB),
        Color(0xFFBBD6F0),
      ]);
      // 同类型两个账户，验证同组内卡与卡之间的间距。
      await createAccount('招商银行', 'savings', strip: strip, opacity: 40);
      await createAccount('工商银行', 'savings');

      await pumpAssets(tester);
      // 用唯一的账户名滚动到账户区（两张卡时 byType 有多匹配，不能作为目标）。
      await tester.scrollUntilVisible(
        find.text('招商银行'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // 不再有分组容器；每个账户各一个 AccountCardRow。
      expect(find.byType(SoftGroupCard), findsNothing);
      final rows = find.byType(AccountCardRow);
      expect(rows, findsNWidgets(2));

      // 每张卡都是圆角 (radiusCard) + 裁切 (Clip.antiAlias) 的独立卡片。
      for (final e in rows.evaluate()) {
        final card = tester.widget<Container>(
          find.ancestor(of: find.byWidget(e.widget), matching: find.byType(Container)).first,
        );
        expect(card.clipBehavior, Clip.antiAlias);
        final deco = card.decoration! as BoxDecoration;
        expect(deco.borderRadius, BorderRadius.circular(AppTokens.radiusCard));
      }

      // 行高仍 72、内边距 10/16（与记一笔同款，未压左右冒充）。
      expect(tester.getSize(rows.first).height, 72);
      final inner = tester.widget<Padding>(
        find.descendant(of: rows.first, matching: find.byType(Padding)).first,
      );
      expect(
        inner.padding,
        const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      );

      // 卡面横条铺满整卡（无上下留白）。
      expect(tester.getSize(find.byType(AccountFaceStrip)).height, 72);

      // 两卡之间为标准卡片间距 gapSection。
      final r1 = tester.getRect(rows.at(0));
      final r2 = tester.getRect(rows.at(1));
      expect(r1.top, lessThan(r2.top));
      expect(r2.top - r1.bottom, closeTo(AppTokens.gapSection, 0.5));
    });

    testWidgets('点击账户卡片进入账户详情（既有交互不退化）', (tester) async {
      await createAccount('现金', 'cash');
      await pumpAssets(tester);
      await tester.scrollUntilVisible(
        find.byType(AccountCardRow),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // 「现金」既是分组标题又是账户名，点击卡片内的那个。
      await tester.tap(find.descendant(
        of: find.byType(AccountCardRow),
        matching: find.text('现金'),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AccountDetailScreen), findsOneWidget);
    });
  });

  group('p32-F4 渲染核验 PNG（三种卡面情形 + 浅色建议）', () {
    Future<File> renderAssets(WidgetTester tester, String name) async {
      final file = await renderToPng(
        tester,
        wrap(const AssetsScreen()),
        '$_outDir/$name',
        size: const Size(420, 620),
        afterPump: () async {
          await tester.scrollUntilVisible(
            find.byType(AccountCardRow),
            320,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final strips = find.byType(AccountFaceStrip);
          for (final e in strips.evaluate()) {
            final w = e.widget as AccountFaceStrip;
            final bytes = w.strip;
            if (bytes != null) {
              await tester.runAsync(() async {
                await precacheImage(
                  MemoryImage(bytes),
                  tester.element(find.byType(AssetsScreen)),
                );
              });
            }
          }
          await tester.pumpAndSettle();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
      return file;
    }

    testWidgets('有卡面（浅色图）', (tester) async {
      final strip = await makeStrip(tester, const [
        Color(0xFFF2F7FD),
        Color(0xFFCBE0F5),
      ]);
      await createAccount('招商银行', 'savings', strip: strip, opacity: 40);
      await renderAssets(tester, 'p32_f4_assets_light.png');
    });

    testWidgets('无卡面', (tester) async {
      await createAccount('现金', 'cash');
      await renderAssets(tester, 'p32_f4_assets_none.png');
    });

    testWidgets('深色图', (tester) async {
      final strip = await makeStrip(tester, const [
        Color(0xFF0B2A4A),
        Color(0xFF2E6BA8),
      ]);
      await createAccount('微信', 'wechat', strip: strip, opacity: 60);
      await renderAssets(tester, 'p32_f4_assets_dark.png');
    });

    testWidgets('账户编辑页卡面区：浅色图建议可见', (tester) async {
      final file = await renderToPng(
        tester,
        wrap(const AccountFormScreen()),
        '$_outDir/p32_f4_face_advice.png',
        size: const Size(420, 900),
        afterPump: () async {
          await tester.scrollUntilVisible(
            find.text('卡面图片'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
      expect(find.text(lightFaceAdvice), findsOneWidget);
    });
  });
}
