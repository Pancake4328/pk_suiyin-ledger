import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_picker_sheet.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十期 F8 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p30_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
    );

AccountBrief _brief({
  required int id,
  required String name,
  required String icon,
  Uint8List? strip,
}) =>
    AccountBrief(
      id: id,
      journalId: 1,
      name: name,
      type: 'savings',
      initialBalance: 0,
      balance: 0,
      icon: icon,
      color: null,
      active: true,
      note: null,
      cardFaceStrip: strip,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Uint8List> stripPng(WidgetTester tester) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      const w = 80, h = 20;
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

  Widget sheetHost(List<AccountBrief> accounts) => Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => showAccountPickerSheet(
                ctx,
                title: '账户',
                accounts: accounts,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );

  testWidgets('F8：条目之间纵向间隔为 6（原 12），横向与内部留白不变',
      (tester) async {
    final strip = await stripPng(tester);
    final accounts = [
      _brief(
          id: 1,
          name: '招商银行储蓄卡',
          icon: 'custom:card_savings',
          strip: strip),
      _brief(id: 2, name: '微信零钱', icon: 'brand:wechat'),
      _brief(id: 3, name: '现金', icon: 'custom:cash'),
    ];

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(Colors.teal),
      home: sheetHost(accounts),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final rows = find.byType(AccountPickerRow);
    expect(rows, findsNWidgets(3));

    // 每条外包一层 bottom:6 的 Padding（三十期 F8 / D12=A）。
    final spacers = find.byWidgetPredicate(
      (w) => w is Padding && w.padding == const EdgeInsets.only(bottom: 6),
    );
    expect(spacers, findsNWidgets(3));

    // 相邻条目实测纵向间隙 == 6（原为 12）。
    final r0 = tester.getRect(rows.at(0));
    final r1 = tester.getRect(rows.at(1));
    final r2 = tester.getRect(rows.at(2));
    expect(r1.top - r0.bottom, closeTo(6, 0.01));
    expect(r2.top - r1.bottom, closeTo(6, 0.01));

    // 横向：列表外侧边距仍为 16（不收窄）。
    final list = tester.widget<ListView>(find.byType(ListView).last);
    final lp = list.padding! as EdgeInsets;
    expect(lp.left, 16);
    expect(lp.right, 16);

    // 条目内部左右 10 / 上下 16 保持不变。
    final inner = tester.widget<Padding>(
      find
          .descendant(of: rows.first, matching: find.byType(Padding))
          .first,
    );
    expect(
      inner.padding,
      const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
    );
  });

  group('F8 渲染核验 PNG（中文可读）', () {
    Future<File> render(
      WidgetTester tester,
      String name,
      List<AccountBrief> accounts, {
      Uint8List? strip,
    }) async {
      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: sheetHost(accounts),
        ),
        '$_outDir/$name',
        size: const Size(420, 560),
        afterPump: () async {
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          if (strip != null) {
            // 让横条内存图完成解码后再截图。
            await tester.runAsync(() async {
              await precacheImage(
                MemoryImage(strip),
                tester.element(find.byType(AccountPickerRow).first),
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

    testWidgets('有卡面横条背景 + 收紧间距出图', (tester) async {
      final strip = await stripPng(tester);
      await render(
        tester,
        'p30_f8_picker_with_strip.png',
        [
          _brief(
              id: 1,
              name: '招商银行储蓄卡',
              icon: 'custom:card_savings',
              strip: strip),
          _brief(id: 2, name: '微信零钱', icon: 'brand:wechat'),
          _brief(id: 3, name: '现金', icon: 'custom:cash'),
        ],
        strip: strip,
      );
    });

    testWidgets('无卡面默认底色 + 收紧间距出图', (tester) async {
      await render(
        tester,
        'p30_f8_picker_no_strip.png',
        [
          _brief(id: 1, name: '招商银行储蓄卡', icon: 'custom:card_savings'),
          _brief(id: 2, name: '微信零钱', icon: 'brand:wechat'),
          _brief(id: 3, name: '现金', icon: 'custom:cash'),
        ],
      );
    });
  });
}
