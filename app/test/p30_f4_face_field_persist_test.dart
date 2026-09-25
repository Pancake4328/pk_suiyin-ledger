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
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_management_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/assets_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

/// 三十期 F4（I3 / D9=B）：卡面 / 遮罩 / 横条字段在编辑入口不再被清空。
class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;
  late ProviderContainer container;
  late AccountsController accounts;
  late int journalId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container.read(authControllerProvider.notifier).register('p30-f4', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    journalId = journals.currentJournalId!;
    accounts = container.read(accountsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  void phoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// 生成一张合法 PNG（表单卡面预览 `Image.memory` 需要真实图片数据）。
  Future<Uint8List> pngBytes(WidgetTester tester, [Color color = const Color(0xFF1565C0)]) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 8, 5),
        Paint()..color = color,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(8, 5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      bytes = data!.buffer.asUint8List();
    });
    return bytes;
  }

  Future<Account> row(int id) => (db.select(db.accounts)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<Account> seeded({
    required Uint8List face,
    required Uint8List strip,
    int opacity = 40,
  }) =>
      accounts.create(
        journalId: journalId,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 100000,
        note: '工资卡',
        cardFace: face,
        cardFaceOpacity: opacity,
        cardFaceStrip: strip,
      );

  group('F4-1 表单字段级保存（直接进表单）', () {
    testWidgets('只拖遮罩滑块 → 保存：卡面/横条原样保留，遮罩按新值', (tester) async {
      phoneViewport(tester);
      final face = await pngBytes(tester);
      final strip = Uint8List.fromList([9, 9, 9, 9]);
      final a = await seeded(face: face, strip: strip, opacity: 40);

      await tester.pumpWidget(wrap(AccountFormScreen(accountId: a.id)));
      await tester.pumpAndSettle();
      expect(find.text('编辑账户'), findsOneWidget);
      expect(find.text('已设置'), findsOneWidget);

      await tester.drag(find.byType(Slider), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, face, reason: '只调遮罩不得清空卡面');
      expect(r.cardFaceStrip, strip, reason: '只调遮罩不得清空横条');
      expect(r.cardFaceOpacity, 0, reason: '遮罩取用户新设定');
    });

    testWidgets('未触碰卡面相关字段 → 保存：三者全部原样', (tester) async {
      phoneViewport(tester);
      final face = await pngBytes(tester);
      final strip = Uint8List.fromList([7, 7, 7]);
      final a = await seeded(face: face, strip: strip, opacity: 40);

      await tester.pumpWidget(wrap(AccountFormScreen(accountId: a.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, face);
      expect(r.cardFaceStrip, strip);
      expect(r.cardFaceOpacity, 40);
    });

    testWidgets('显式移除卡面 → 保存：卡面与横条都清空（既有语义不退化）', (tester) async {
      phoneViewport(tester);
      final face = await pngBytes(tester);
      final strip = Uint8List.fromList([6, 6, 6]);
      final a = await seeded(face: face, strip: strip, opacity: 40);

      await tester.pumpWidget(wrap(AccountFormScreen(accountId: a.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除卡面图片'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, isNull);
      expect(r.cardFaceStrip, isNull);
    });

    testWidgets('换新卡面（含新横条）→ 保存：二者都更新、遮罩回建议值', (tester) async {
      phoneViewport(tester);
      final oldFace = await pngBytes(tester);
      final oldStrip = Uint8List.fromList([1, 1, 1]);
      final newFace = await pngBytes(tester, const Color(0xFF2E7D32));
      final newStrip = Uint8List.fromList([2, 2, 2, 2, 2]);
      final a = await seeded(face: oldFace, strip: oldStrip, opacity: 40);

      await tester.pumpWidget(wrap(AccountFormScreen(
        accountId: a.id,
        pickCardFaceBytes: () async => Uint8List.fromList([1, 2, 3]),
        cropCardFaces: (context, bytes) async => CardFaceCropResult(
          cardFace: newFace,
          cardFaceStrip: newStrip,
          cardFaceOpacity: 55,
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('卡面图片'));
      await tester.pumpAndSettle();
      // 等「已选择卡面」提示条消失，避免遮住底部保存按钮。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, newFace);
      expect(r.cardFaceStrip, newStrip);
      expect(r.cardFaceOpacity, isNotNull);
    });
  });

  group('F4-2 三个入口贯通', () {
    testWidgets('账户详情页入口：编辑 → 只调遮罩保存，卡面/横条保留',
        (tester) async {
      phoneViewport(tester);
      final face = await pngBytes(tester);
      final strip = Uint8List.fromList([5, 5, 5, 5, 5]);
      final a = await seeded(face: face, strip: strip, opacity: 40);

      await tester.pumpWidget(wrap(AccountDetailScreen(accountId: a.id)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('编辑账户'), findsOneWidget);

      await tester.drag(find.byType(Slider), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, face, reason: '详情页入口不得清空卡面');
      expect(r.cardFaceStrip, strip, reason: '详情页入口不得清空横条');
      expect(r.cardFaceOpacity, 0);
    });

    testWidgets('账户管理页入口：编辑后直接保存，卡面仍在', (tester) async {
      phoneViewport(tester);
      final face = await pngBytes(tester);
      final strip = Uint8List.fromList([3, 3, 3]);
      final a = await seeded(face: face, strip: strip, opacity: 40);

      await tester.pumpWidget(wrap(const AccountsManagementScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('编辑账户'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final r = await row(a.id);
      expect(r.cardFace, face, reason: '管理页入口保存不得清空卡面（原缺陷）');
      expect(r.cardFaceStrip, strip);
      expect(r.cardFaceOpacity, 40);
    });

    testWidgets('资产页入口：新建账户打开空白表单（无历史字段）', (tester) async {
      phoneViewport(tester);
      await tester.pumpWidget(wrap(const AssetsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('新建账户'));
      await tester.pumpAndSettle();
      expect(find.text('新建账户'), findsOneWidget, reason: '进入新建态表单');
      expect(find.text('未设置'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  });
}
