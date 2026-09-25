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
import 'package:suiyin_ledger/src/features/accounts/account_form_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

/// 二十八期 F2：账户编辑导入卡面流程回归。
///
/// - 选图后**必须进裁剪页**（此处用注入的裁剪函数代表裁剪页结果）；
/// - **取消 = 不改变原卡面**；确认才写入并保存；
/// - 可移除 → 恢复默认；保存后持久化（load 可读回）。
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
    final AuthController auth = container.read(authControllerProvider.notifier);
    final JournalsController journals =
        container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    await auth.register('face-flow', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      );

  /// 生成一张合法的小 PNG（表单预览 `Image.memory` 需要真实图片数据）。
  Future<Uint8List> pngBytes(WidgetTester tester) async {
    late Uint8List bytes;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 8, 5),
        Paint()..color = const Color(0xFF1565C0),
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

  testWidgets('选图后进入裁剪；取消 → 卡面保持「未设置」，不改动', (tester) async {
    var pickCalled = 0;
    var cropCalled = 0;
    await tester.pumpWidget(wrap(AccountFormScreen(
      pickCardFaceBytes: () async {
        pickCalled++;
        return Uint8List.fromList([1, 2, 3]);
      },
      cropCardFaces: (context, bytes) async {
        cropCalled++;
        expect(bytes, Uint8List.fromList([1, 2, 3]));
        return null; // 取消裁剪
      },
    )));
    await tester.pumpAndSettle();

    expect(find.text('未设置'), findsOneWidget);
    await tester.tap(find.text('卡面图片'));
    await tester.pumpAndSettle();

    expect(pickCalled, 1);
    expect(cropCalled, 1, reason: '选图后必须经过裁剪结果（此处为取消）');
    expect(find.text('未设置'), findsOneWidget, reason: '取消不改动原卡面');
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('确认裁剪 → 显示已设置；保存后落库为新卡面 + 横条（D12）', (tester) async {
    final cropped = await pngBytes(tester);
    final strip = Uint8List.fromList([7, 7, 7, 7, 7, 7]);
    var stripCropCalled = 0;
    await tester.pumpWidget(wrap(AccountFormScreen(
      pickCardFaceBytes: () async => Uint8List.fromList([1, 2, 3]),
      cropCardFaces: (context, bytes) async {
        stripCropCalled++;
        return CardFaceCropResult(
          cardFace: cropped,
          cardFaceStrip: strip,
          cardFaceOpacity: 55,
        );
      },
    )));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, '卡面卡');
    await tester.tap(find.text('卡面图片'));
    await tester.pumpAndSettle();
    expect(find.text('已设置'), findsOneWidget);

    // 等「已选择卡面」提示条消失，避免遮住底部保存按钮。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final row = await db.select(db.accounts).getSingle();
    expect(row.name, '卡面卡');
    expect(row.cardFace, cropped);
    expect(stripCropCalled, 1, reason: '一体化裁剪页一次产出卡面 + 列表行横条（F5）');
    expect(row.cardFaceStrip, strip);
  });

  testWidgets('编辑：移除卡面 → 保存后 cardFace 置空（恢复默认）', (tester) async {
    // 放大视口，保证「移除卡面图片」与底部保存按钮都在可点击范围内。
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final face = await pngBytes(tester);
    final existing = await accounts.create(
        journalId: journalId, name: '旧卡', type: 'savings', cardFace: face);

    await tester.pumpWidget(wrap(AccountFormScreen(accountId: existing.id)));
    await tester.pumpAndSettle();
    expect(find.text('已设置'), findsOneWidget);

    await tester.tap(find.text('移除卡面图片'));
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final row = await (db.select(db.accounts)
          ..where((t) => t.id.equals(existing.id)))
        .getSingle();
    expect(row.cardFace, isNull);
  });

  test('持久化：保存卡面后 load 仍能读回（重进 App 仍在）', () async {
    final face = Uint8List.fromList([11, 22, 33, 44]);
    final a = await accounts.create(
        journalId: journalId, name: '持久卡', type: 'savings', cardFace: face);

    await accounts.load();
    final brief = accounts.state.firstWhere((x) => x.id == a.id);
    expect(brief.cardFace, face);
  });

  test('F6：遮罩不透明度持久化（重进 load 仍在）与 0/100 边界', () async {
    final face = Uint8List.fromList([9, 9, 9]);
    final a = await accounts.create(
      journalId: journalId,
      name: '遮罩卡',
      type: 'savings',
      cardFace: face,
      cardFaceOpacity: 0,
    );
    await accounts.load();
    expect(accounts.state.firstWhere((x) => x.id == a.id).cardFaceOpacity, 0,
        reason: '0% 是合法值，重进应仍在');
    await accounts.update(a.id, cardFaceOpacity: 100);
    await accounts.load();
    expect(accounts.state.firstWhere((x) => x.id == a.id).cardFaceOpacity, 100);
  });

  testWidgets('F6：遮罩不透明度滑块可无极调节并实时预览', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final face = await pngBytes(tester); // 深蓝 → 建议 55
    final existing = await accounts.create(
        journalId: journalId, name: '滑块卡', type: 'savings', cardFace: face);

    await tester.pumpWidget(wrap(AccountFormScreen(accountId: existing.id)));
    await tester.pumpAndSettle();

    // 未设置遮罩 → 显示按亮度建议值（深色 55）。
    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    expect(tester.widget<Slider>(slider).value, 55.0);
    expect(find.text('55%'), findsOneWidget);

    // 拖到最左 → 0%（不叠遮罩），实时预览数值同步。
    await tester.drag(slider, const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);
    expect(find.text('0%'), findsOneWidget);

    // 保存后持久化到该账户。
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final row = await (db.select(db.accounts)
          ..where((t) => t.id.equals(existing.id)))
        .getSingle();
    expect(row.cardFaceOpacity, 0);
  });
}
