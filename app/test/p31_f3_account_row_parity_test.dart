import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_picker_sheet.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/assets_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/tx_edit_screen.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';
import 'package:suiyin_ledger/src/shared/ui/account_card_row.dart';
import 'package:suiyin_ledger/src/shared/ui/account_face_strip.dart';
import 'package:suiyin_ledger/src/shared/ui/picker_row.dart';

import 'support/render_helper.dart';

/// 三十一期 F3 渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p31_render';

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
  late int categoryId;
  late Uint8List strip;
  late AccountBrief account;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.categories).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p31-f3', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    categoryId = (await container
            .read(categoriesControllerProvider.notifier)
            .create(journalId: journalId, name: '餐饮', type: 'expense'))
        .id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Uint8List> makeStrip(WidgetTester tester) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      const int w = 400, h = 100;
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

  Future<AccountBrief> createFaceAccount(int opacity) async {
    final ctrl = container.read(accountsControllerProvider.notifier);
    final created = await ctrl.create(
      journalId: journalId,
      name: '招商银行储蓄卡',
      type: 'savings',
      initialBalance: 200000,
      icon: 'custom:card_savings',
      cardFaceStrip: strip,
      cardFaceOpacity: opacity,
    );
    await ctrl.load();
    return container
        .read(accountsControllerProvider)
        .firstWhere((a) => a.id == created.id);
  }

  Future<Transaction> insertTx(int accountId) async {
    final now = DateTime(2026, 9, 1, 10, 30);
    final id = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: accountId,
            type: 'expense',
            amount: 3550,
            categoryId: Value(categoryId),
            datetime: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Widget wrap(Widget home) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _cjkTheme(AppTheme.light(Colors.teal)),
          home: home,
        ),
      );

  Future<void> pumpAssets(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const AssetsScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('资产页与记一笔账户条同源同高（72）', (tester) async {
    strip = await makeStrip(tester);
    account = await createFaceAccount(60);

    // 资产页
    await pumpAssets(tester);
    final assetsRow = find.byType(AccountCardRow);
    expect(assetsRow, findsOneWidget);
    final assetsH = tester.getSize(assetsRow).height;

    // 记一笔账户选择弹层
    await tester.pumpWidget(wrap(
      Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () =>
                  showAccountPickerSheet(ctx, title: '账户', accounts: [account]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final pickerRow = find.byType(AccountPickerRow);
    expect(pickerRow, findsOneWidget);
    final pickerH = tester.getSize(pickerRow).height;

    // 同高 → 同一长宽比；且卡面横条填满条目（无上下露白）。
    expect(assetsH, 72);
    expect(pickerH, 72);
    expect(assetsH, pickerH);
    expect(tester.getSize(find.byType(AccountFaceStrip).first).height, 72,
        reason: '卡面横条铺满条目高度');
  });

  testWidgets('编辑页账户选择与记一笔同款：自有图标 + 卡面横条 + 无钱包固定图标',
      (tester) async {
    strip = await makeStrip(tester);
    account = await createFaceAccount(60);
    final tx = await insertTx(account.id);

    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(TxEditScreen(tx: tx)));
    await tester.pumpAndSettle();

    final row = find.widgetWithText(PickerRow, '账户');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    // 复用记一笔的共享行。
    expect(find.byType(AccountPickerRow), findsWidgets);
    expect(find.byType(AccountCardRow), findsWidgets);
    // 显示账户自己的图标（不是固定的钱包图标）。
    expect(
      find.byWidgetPredicate(
        (w) => w is StoredIcon && w.stored == 'custom:card_savings',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.account_balance_wallet_outlined), findsNothing,
        reason: '不再是固定钱包图标');
    // 卡面横条背景 + 与记一笔同高。
    expect(find.byType(AccountFaceStrip), findsOneWidget);
    expect(tester.getSize(find.byType(AccountPickerRow).first).height, 72);
  });

  testWidgets('编辑页硬约束：不允许切换支出/收入', (tester) async {
    strip = await makeStrip(tester);
    account = await createFaceAccount(0);
    final tx = await insertTx(account.id);

    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(TxEditScreen(tx: tx)));
    await tester.pumpAndSettle();

    // 只读类型横幅，无「收入」切换入口。
    expect(find.text('支出 · 餐饮'), findsOneWidget);
    expect(find.text('收入'), findsNothing);
  });

  test('三处账户行同源（无平行实现）', () {
    final picker = File(
            'lib/src/features/accounts/account_picker_sheet.dart')
        .readAsStringSync();
    final assets =
        File('lib/src/features/accounts/assets_screen.dart').readAsStringSync();
    final edit = File(
            'lib/src/features/transactions/tx_edit_screen.dart')
        .readAsStringSync();
    expect(picker.contains('AccountCardRow'), isTrue);
    expect(assets.contains('AccountCardRow'), isTrue);
    expect(edit.contains('showAccountPickerSheet'), isTrue);
    // 资产页不得再自写账户行布局（去掉 SoftListTile 旧实现）。
    expect(assets.contains('SoftListTile('), isFalse);
  });

  group('p31-F3 渲染核验 PNG（中文可读）', () {
    testWidgets('资产页与记一笔账户条并排对比（同宽同高）', (tester) async {
      strip = await makeStrip(tester);
      account = await createFaceAccount(60);

      Widget panel(String label, Widget row) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
              row,
            ],
          );

      final file = await renderToPng(
        tester,
        Theme(
          data: _cjkTheme(AppTheme.light(Colors.teal)),
          child: Scaffold(
            backgroundColor: AppTokens.bg,
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  panel(
                    '记一笔账户条（高 72）',
                    AccountPickerRow(
                      account: account,
                      selected: false,
                      onTap: () {},
                    ),
                  ),
                  const SizedBox(height: 10),
                  panel(
                    '资产页账户条（高 72，余额尾部）',
                    AccountCardRow(
                      icon: account.icon,
                      name: account.name,
                      strip: account.cardFaceStrip,
                      opacity: account.cardFaceOpacity,
                      trailing: const Text(
                        '¥2,000.00',
                        style: TextStyle(
                          fontSize: AppTokens.fontTrailingValue,
                          fontWeight: FontWeight.w600,
                          color: Colors.teal,
                        ),
                      ),
                      onTap: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        '$_outDir/p31_f3_compare.png',
        size: const Size(420, 240),
        afterPump: () async {
          await tester.runAsync(() async {
            await precacheImage(
              MemoryImage(strip),
              tester.element(find.byType(AccountPickerRow).first),
            );
          });
          await tester.pump();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('资产页整页（账户条加高）出图', (tester) async {
      strip = await makeStrip(tester);
      account = await createFaceAccount(60);
      await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '现金',
            type: 'cash',
            initialBalance: 100,
          );
      final file = await renderToPng(
        tester,
        wrap(const AssetsScreen()),
        '$_outDir/p31_f3_assets.png',
        size: const Size(420, 1080),
        afterPump: () async {
          await tester.runAsync(() async {
            await precacheImage(
              MemoryImage(strip),
              tester.element(find.byType(AssetsScreen)),
            );
          });
          await tester.pump();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('编辑页账户选择（与记一笔同款）出图', (tester) async {
      strip = await makeStrip(tester);
      account = await createFaceAccount(60);
      final tx = await insertTx(account.id);
      final file = await renderToPng(
        tester,
        wrap(TxEditScreen(tx: tx)),
        '$_outDir/p31_f3_edit_picker.png',
        size: const Size(420, 720),
        afterPump: () async {
          final row = find.widgetWithText(PickerRow, '账户');
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            await precacheImage(
              MemoryImage(strip),
              tester.element(find.byType(AccountPickerRow).first),
            );
          });
          await tester.pump();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
