import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_picker_sheet.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/account_balance_text.dart';

AccountBrief brief({
  required int id,
  required String name,
  required int balanceFen,
  String icon = 'custom:cash',
  Uint8List? strip,
  int? opacity,
}) =>
    AccountBrief(
      id: id,
      journalId: 1,
      name: name,
      type: 'savings',
      initialBalance: 0,
      balance: balanceFen,
      icon: icon,
      color: null,
      active: true,
      note: null,
      cardFaceStrip: strip,
      cardFaceOpacity: opacity,
    );

/// 三十三期 F4：账户选择弹层每个条目右侧显示对应余额（含卡面条目）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  Widget host(List<AccountBrief> accounts) => MaterialApp(
        theme: AppTheme.light(Colors.teal),
        home: Scaffold(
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
        ),
      );

  testWidgets('弹层每条右侧显示对应余额，且与名称同行垂直居中', (tester) async {
    final strip = await stripPng(tester);
    final accounts = [
      brief(
        id: 1,
        name: '招商银行储蓄卡',
        balanceFen: 1234567,
        icon: 'custom:card_savings',
        strip: strip,
        opacity: 60,
      ),
      brief(id: 2, name: '微信零钱', balanceFen: 8800, icon: 'brand:wechat'),
      brief(id: 3, name: '信用卡', balanceFen: -50000, icon: 'custom:card_credit'),
    ];

    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(accounts));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // 等卡面解码，避免离屏异常。
    await tester.runAsync(() async {
      await precacheImage(
        MemoryImage(strip),
        tester.element(find.byType(AccountPickerRow).first),
      );
    });
    await tester.pump();

    final rows = find.byType(AccountPickerRow);
    expect(rows, findsNWidgets(3));

    // 每一条都各自有余额，且顺序与账户一致（有/无卡面、正/负余额）。
    for (var i = 0; i < accounts.length; i++) {
      final bal = find.descendant(
        of: rows.at(i),
        matching: find.byType(AccountBalanceText),
      );
      expect(bal, findsOneWidget, reason: '第 $i 条应显示余额');
      expect(
        tester.widget<AccountBalanceText>(bal).balanceFen,
        accounts[i].balance,
      );
    }

    // 余额与名称同一行、垂直居中（中心 dy 接近）。
    final nameCenter = tester.getCenter(find.text('招商银行储蓄卡'));
    final balCenter = tester.getCenter(find.byType(AccountBalanceText).first);
    expect((nameCenter.dy - balCenter.dy).abs(), lessThan(4),
        reason: '余额应与名称同行垂直居中');

    // 卡片形态/高度未变（沿用 AccountCardRow 的 72 高）。
    expect(tester.getSize(rows.first).height, 72);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选中项：余额仍在右侧，选中勾落在余额右侧', (tester) async {
    final accounts = [
      brief(id: 1, name: '现金', balanceFen: 100),
      brief(id: 2, name: '微信零钱', balanceFen: 200),
    ];
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(Colors.teal),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => showAccountPickerSheet(
                ctx,
                title: '账户',
                accounts: accounts,
                current: 2,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final selectedRow = find.byType(AccountPickerRow).at(1);
    expect(
      find.descendant(
          of: selectedRow, matching: find.byType(AccountBalanceText)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selectedRow, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    // 勾在余额右侧。
    final balRight = tester
        .getBottomRight(find.descendant(
            of: selectedRow, matching: find.byType(AccountBalanceText)))
        .dx;
    final checkCenter = tester
        .getCenter(find.descendant(
            of: selectedRow, matching: find.byIcon(Icons.check)))
        .dx;
    expect(checkCenter, greaterThan(balRight - 2));
  });
}
