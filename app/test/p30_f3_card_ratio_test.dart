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
import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/account_detail_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十期 F3 渲染核验输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outDir = '/home/pancake/p30_render';

/// 在 AppTheme 之上补齐中文字体（render_helper 已注册 CJK/Latin）。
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

/// 三十期 F3：卡面比例单点真源（裁剪 = 展示 = 同一常量）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  AccountBrief brief({Uint8List? face}) => AccountBrief(
        id: 1,
        journalId: 1,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 32800,
        balance: 32800,
        icon: '💳',
        color: null,
        active: true,
        note: null,
        cardFace: face,
      );

  group('F3-1 比例单点真源', () {
    test('统一常量 cardFaceAspectRatio == 1.6', () {
      expect(cardFaceAspectRatio, 1.6);
    });

    test('裁剪两级比例均为唯一常量（卡面 1.6 / 横条 4:1）', () {
      // 三十期 F5：裁剪页改为两段式后不再接受自定义比例，卡面一律走
      // cardFaceAspectRatio、横条一律走 cardFaceStripAspectRatio，杜绝第二套口径。
      expect(cardFaceAspectRatio, 1.6);
      expect(cardFaceStripAspectRatio, 4.0);
      expect(cardFaceOutputHeight, 680);
    });

    test('裁剪输出宽度 = 高度 × 统一比例（680 × 1.6 = 1088）', () {
      expect(cardFaceOutputHeight, 680);
      expect((cardFaceOutputHeight * cardFaceAspectRatio).round(), 1088);
    });

    testWidgets('详情页卡面 AspectRatio 与裁剪默认比例相等（同源）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: AccountBalanceCard(
                  account: brief(face: Uint8List.fromList(const [1, 2, 3])),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final ratio = tester
          .widget<AspectRatio>(find.descendant(
            of: find.byType(AccountBalanceCard),
            matching: find.byType(AspectRatio),
          ))
          .aspectRatio;
      expect(ratio, cardFaceAspectRatio,
          reason: '展示比例必须与裁剪取景框/输出比例同一常量');
    });
  });

  group('F3-3 渲染核验（详情页有/无卡面 + 前后对比）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p30-f3', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      journalId = journals.currentJournalId!;
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    /// 生成一张 ≈1.588（旧银行卡口径）的深色卡面字节，模拟存量数据。
    Future<Uint8List> legacyFace(WidgetTester tester) async {
      late Uint8List bytes;
      await tester.runAsync(() async {
        const int w = 540, h = 340;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(w.toDouble(), h.toDouble()),
              const [Color(0xFF0B2A4A), Color(0xFF123F6B)],
            ),
        );
        final image = await recorder.endRecording().toImage(w, h);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        bytes = data!.buffer.asUint8List();
      });
      return bytes;
    }

    Future<int> createAccount({Uint8List? face}) async {
      final a = await container
          .read(accountsControllerProvider.notifier)
          .create(
            journalId: journalId,
            name: '招商银行储蓄卡',
            type: 'savings',
            initialBalance: 1234567,
            note: '工资卡',
            cardFace: face,
          );
      return a.id;
    }

    testWidgets('详情页·有卡面（存量旧比例字节 → cover 不变形、按统一比例展示）',
        (tester) async {
      final face = await legacyFace(tester);
      final id = await createAccount(face: face);

      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: AccountDetailScreen(accountId: id),
          ),
        ),
        '$_outDir/p30_f3_detail_with_face.png',
        size: const Size(420, 520),
        afterPump: () async {
          await tester.runAsync(() async {
            await precacheImage(
              MemoryImage(face),
              tester.element(find.byType(AccountBalanceCard)),
            );
          });
          await tester.pump();
        },
      );

      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(tester.takeException(), isNull);

      // 二进制比例不变（旧 1.588 字节未被改写）；展示框仍为统一 1.6，cover 裁切不变形。
      final ratio = tester
          .widget<AspectRatio>(find.descendant(
            of: find.byType(AccountBalanceCard),
            matching: find.byType(AspectRatio),
          ))
          .aspectRatio;
      expect(ratio, cardFaceAspectRatio);
      final image = tester.widget<Image>(find.descendant(
        of: find.byType(AccountBalanceCard),
        matching: find.byType(Image),
      ));
      expect(image.fit, BoxFit.cover);
    });

    testWidgets('详情页·无卡面（保持默认底色 + 统一比例）', (tester) async {
      final id = await createAccount();
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: AccountDetailScreen(accountId: id),
          ),
        ),
        '$_outDir/p30_f3_detail_without_face.png',
        size: const Size(420, 520),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(
        find.descendant(
          of: find.byType(AccountBalanceCard),
          matching: find.byType(Image),
        ),
        findsNothing,
        reason: '无卡面不渲染图片',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('前后对比图：旧 1.45 vs 新 1.6（同宽下新卡更扁）', (tester) async {
      Widget ratioCard(String caption, double ratio, Color color) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 160,
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Text(
                        '${ratio.toStringAsFixed(2)}\n$caption',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(caption, style: const TextStyle(fontSize: 12)),
            ],
          );

      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: Scaffold(
            backgroundColor: AppTokens.bg,
            appBar: AppBar(title: const Text('卡面比例前后对比')),
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ratioCard('旧（29期展示）', 1.45, const Color(0xFF6B7280)),
                  ratioCard('新（30期统一）', cardFaceAspectRatio,
                      const Color(0xFF3E5A9C)),
                ],
              ),
            ),
          ),
        ),
        '$_outDir/p30_f3_ratio_compare.png',
        size: const Size(420, 320),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
    });
  });
}
