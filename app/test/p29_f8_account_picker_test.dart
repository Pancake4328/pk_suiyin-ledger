import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_picker_sheet.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';

import 'support/render_helper.dart';

/// 二十九期 F8 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p29_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
    );

AccountBrief brief({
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

  /// 生成一张 80×20 的横条 PNG（模拟 cardFaceStrip）。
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

  /// 仅页面本身（不含 MaterialApp）：渲染时由 render_helper 提供，避免内层主题覆盖 CJK。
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

  testWidgets('账户选择行：各自图标 + D13 版式 + 横条背景（有/无两态）', (tester) async {
    final strip = await stripPng(tester);
    final withStrip = brief(
      id: 1,
      name: '招商银行储蓄卡',
      icon: 'custom:card_savings',
      strip: strip,
    );
    final noStrip = brief(id: 2, name: '微信零钱', icon: 'brand:wechat');

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(Colors.teal),
      home: sheetHost([withStrip, noStrip]),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AccountPickerRow), findsNWidgets(2));

    // 各账户显示自己的图标。
    expect(
      find.byWidgetPredicate(
        (w) => w is StoredIcon && w.stored == 'custom:card_savings',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is StoredIcon && w.stored == 'brand:wechat',
      ),
      findsOneWidget,
    );

    // 仅带横条的账户渲染背景图（无卡面者保持默认底色）。
    expect(find.byType(Image), findsOneWidget);

    // D13：列表整体左右外边距保持 16（不收窄）。
    final list = tester.widget<ListView>(find.byType(ListView).last);
    final lp = list.padding! as EdgeInsets;
    expect(lp.left, 16);
    expect(lp.right, 16);

    // D13：条目内部左右内边距收紧为 10、上下加大为 16。
    final inner = tester.widget<Padding>(
      find
          .descendant(
            of: find.byType(AccountPickerRow).first,
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(inner.padding, const EdgeInsets.symmetric(horizontal: 10, vertical: 16));
  });

  Future<void> renderPicker(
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
  }

  testWidgets('渲染核验：账户选择有卡面横条 / 无卡面两态', (tester) async {
    final strip = await stripPng(tester);
    await renderPicker(
      tester,
      'p29_f8_account_picker.png',
      [
        brief(
          id: 1,
          name: '招商银行储蓄卡',
          icon: 'custom:card_savings',
          strip: strip,
        ),
        brief(id: 2, name: '微信零钱', icon: 'brand:wechat'),
        brief(id: 3, name: '现金', icon: 'custom:cash'),
      ],
      strip: strip,
    );
  });
}
