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
import 'package:suiyin_ledger/src/shared/ui/account_face_strip.dart';
import 'package:suiyin_ledger/src/shared/ui/picker_row.dart';

import 'support/render_helper.dart';

/// 三十一期 F2 渲染核验输出目录（刻意不用 /tmp）。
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

  // ── 1) 统一取值入口 ──
  group('p31-F2 遮罩统一取值入口 faceStripMaskOpacity', () {
    test('0=原样 / 100=最浓 / 未设置=默认72 / 越界夹取', () {
      expect(faceStripMaskOpacity(0), 0);
      expect(faceStripMaskOpacity(100), 100);
      expect(faceStripMaskOpacity(37), 37);
      expect(faceStripMaskOpacity(null), faceStripDefaultMaskOpacity);
      expect(faceStripMaskOpacity(-5), 0);
      expect(faceStripMaskOpacity(150), 100);
    });

    test('遮罩色 alpha 随不透明度线性变化', () {
      expect(faceStripMaskColor(0).a, 0);
      expect(faceStripMaskColor(100).a, closeTo(1, 1e-6));
      expect(faceStripMaskColor(60).a, closeTo(0.6, 1e-6));
    });
  });

  group('p31-F2 三处渲染取值一致 + 同步变化', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;
    late int categoryId;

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
      await container.read(authControllerProvider.notifier).register('p31-f2', 'pw');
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

    Future<AccountBrief> createFaceAccount({
      required Uint8List strip,
      required int opacity,
    }) async {
      final ctrl = container.read(accountsControllerProvider.notifier);
      final created = await ctrl.create(
        journalId: journalId,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 200000,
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

    Widget pickerHost(List<AccountBrief> accounts) => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _cjkTheme(AppTheme.light(Colors.teal)),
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
          ),
        );

    Future<void> pumpAssets(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _cjkTheme(AppTheme.light(Colors.teal)),
            home: const AssetsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pumpEdit(WidgetTester tester, Transaction tx) async {
      tester.view.physicalSize = const Size(420, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _cjkTheme(AppTheme.light(Colors.teal)),
            home: TxEditScreen(tx: tx),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    int onlyStripOpacity() => stripOpacityOf(find.byType(AccountFaceStrip).first);

    // 三处渲染同源：都走共享 AccountFaceStrip / faceStripMaskOpacity。
    test('三处渲染均引用共享实现，资产页/弹层无写死的 0.72 白遮罩', () {
      const files = {
        '记一笔弹层': (
          'lib/src/features/accounts/account_picker_sheet.dart',
          'AccountFaceStrip',
        ),
        '资产页': (
          'lib/src/features/accounts/assets_screen.dart',
          'AccountFaceStrip',
        ),
        '编辑页': (
          'lib/src/features/transactions/tx_edit_screen.dart',
          'showAccountPickerSheet',
        ),
      };
      for (final e in files.entries) {
        final src = File(e.value.$1).readAsStringSync();
        expect(src.contains(e.value.$2), isTrue,
            reason: '${e.key} 应走共享实现（${e.value.$2}）');
      }
      for (final f in [
        'lib/src/features/accounts/account_picker_sheet.dart',
        'lib/src/features/accounts/assets_screen.dart',
      ]) {
        expect(File(f).readAsStringSync().contains('alpha: 0.72'), isFalse,
            reason: '$f 不得再写死固定白遮罩');
      }
    });

    testWidgets('记一笔账户选择弹层：遮罩取 cardFaceOpacity=30', (tester) async {
      final strip = await makeStrip(tester);
      final account = await createFaceAccount(strip: strip, opacity: 30);
      await tester.pumpWidget(pickerHost([account]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountPickerRow), findsWidgets);
      expect(onlyStripOpacity(), faceStripMaskOpacity(30));
    });

    testWidgets('资产页账户条目：遮罩取 cardFaceOpacity=30', (tester) async {
      final strip = await makeStrip(tester);
      await createFaceAccount(strip: strip, opacity: 30);
      await pumpAssets(tester);
      expect(onlyStripOpacity(), faceStripMaskOpacity(30));
    });

    testWidgets('编辑页账户选择：与记一笔同款共享遮罩（30）', (tester) async {
      final strip = await makeStrip(tester);
      final account = await createFaceAccount(strip: strip, opacity: 30);
      final tx = await insertTx(account.id);
      await pumpEdit(tester, tx);
      final row = find.widgetWithText(PickerRow, '账户');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(AccountPickerRow), findsWidgets);
      expect(onlyStripOpacity(), faceStripMaskOpacity(30));
    });

    testWidgets('调遮罩 30 → 80 后资产页与记一笔弹层同步变化', (tester) async {
      final strip = await makeStrip(tester);
      final account = await createFaceAccount(strip: strip, opacity: 30);
      await container
          .read(accountsControllerProvider.notifier)
          .update(account.id, cardFaceOpacity: 80);
      await container.read(accountsControllerProvider.notifier).load();
      final updated = container
          .read(accountsControllerProvider)
          .firstWhere((a) => a.id == account.id);

      await pumpAssets(tester);
      expect(onlyStripOpacity(), 80);

      await tester.pumpWidget(pickerHost([updated]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(onlyStripOpacity(), 80);
    });

    testWidgets('无卡面账户不受影响（无 AccountFaceStrip 背景）', (tester) async {
      await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '现金',
            type: 'cash',
            initialBalance: 100,
          );
      await pumpAssets(tester);
      expect(find.byType(AccountFaceStrip), findsNothing);
      expect(find.text('现金'), findsWidgets);
    });
  });

  // ── 2) 渲染核验：同一账户 0 / 60 / 100 在三页的遮罩 ──
  group('p31-F2 渲染核验 PNG（中文可读）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;
    late int categoryId;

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
          .register('p31-f2r', 'pw');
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

    Widget pickerHost(List<AccountBrief> accounts, Uint8List strip) =>
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: Scaffold(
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
          ),
        );

    Future<AccountBrief> createAccount(Uint8List strip, int opacity) async {
      final ctrl = container.read(accountsControllerProvider.notifier);
      final created = await ctrl.create(
        journalId: journalId,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 200000,
        cardFaceStrip: strip,
        cardFaceOpacity: opacity,
      );
      await ctrl.load();
      return container
          .read(accountsControllerProvider)
          .firstWhere((a) => a.id == created.id);
    }

    Future<void> precacheStrip(
      WidgetTester tester,
      Uint8List strip,
      Finder anchor,
    ) async {
      await tester.runAsync(() async {
        await precacheImage(MemoryImage(strip), tester.element(anchor));
      });
      await tester.pump();
    }

    for (final v in [0, 60, 100]) {
      testWidgets('渲染 记一笔账户选择 遮罩 $v%', (tester) async {
        final strip = await makeStrip(tester);
        final account = await createAccount(strip, v);
        final file = await renderToPng(
          tester,
          pickerHost([account], strip),
          '$_outDir/p31_f2_picker_$v.png',
          size: const Size(420, 300),
          afterPump: () async {
            await tester.tap(find.text('open'));
            await tester.pumpAndSettle();
            await precacheStrip(
                tester, strip, find.byType(AccountPickerRow).first);
          },
        );
        expect(file.existsSync(), isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('渲染 资产页账户条目 遮罩 $v%', (tester) async {
        final strip = await makeStrip(tester);
        await createAccount(strip, v);
        final file = await renderToPng(
          tester,
          UncontrolledProviderScope(
            container: container,
            child: Theme(
              data: _cjkTheme(AppTheme.light(Colors.teal)),
              child: const AssetsScreen(),
            ),
          ),
          '$_outDir/p31_f2_assets_$v.png',
          size: const Size(420, 1080),
          afterPump: () async {
            await precacheStrip(tester, strip, find.byType(AssetsScreen));
          },
        );
        expect(file.existsSync(), isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('渲染 编辑页账户选择 遮罩 $v%', (tester) async {
        final strip = await makeStrip(tester);
        final account = await createAccount(strip, v);
        final tx = await insertTx(account.id);
        final file = await renderToPng(
          tester,
          UncontrolledProviderScope(
            container: container,
            child: Theme(
              data: _cjkTheme(AppTheme.light(Colors.teal)),
              child: TxEditScreen(tx: tx),
            ),
          ),
          '$_outDir/p31_f2_edit_$v.png',
          size: const Size(420, 720),
          afterPump: () async {
            await tester.tap(find.widgetWithText(PickerRow, '账户'));
            await tester.pumpAndSettle();
            await precacheStrip(
                tester, strip, find.byType(AccountPickerRow).first);
          },
        );
        expect(file.existsSync(), isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// 从 [AccountFaceStrip] finder 取 opacity（提取以便多处复用/内联失败更清晰）。
int stripOpacityOf(Finder finder) {
  final widget = finder.evaluate().single.widget as AccountFaceStrip;
  return widget.opacity;
}
