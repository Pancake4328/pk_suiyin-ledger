import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_form_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十二期 F2：本文件验证「底部有固定保存按钮的页面，提示上抬不遮挡」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await container
        .read(authControllerProvider.notifier)
        .register('p32-f2', 'pw');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    final journalId = journals.currentJournalId!;
    await container.read(accountsControllerProvider.notifier).create(
          journalId: journalId,
          name: '现金',
          type: 'cash',
          initialBalance: 0,
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Widget harness(Widget page) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(Colors.teal),
          navigatorKey: appNavigatorKey,
          scaffoldMessengerKey: appScaffoldMessengerKey,
          navigatorObservers: [appToastRouteObserver],
          home: page,
        ),
      );

  /// 1×1 透明 PNG（合法图片，避免 Image.memory 解码异常）。
  final Uint8List tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  /// 选择卡面返回结果的注入桩（避免真实选图/裁剪）。
  AccountFormScreen formWithInjectedCrop() => AccountFormScreen(
        pickCardFaceBytes: () async => tinyPng,
        cropCardFaces: (context, bytes) async => CardFaceCropResult(
          cardFace: tinyPng,
          cardFaceStrip: tinyPng,
          cardFaceOpacity: 50,
        ),
      );

  testWidgets('选择卡面提示上抬到保存按钮之上（不与按钮相交）', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(harness(formWithInjectedCrop()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('卡面图片'));
    await tester.pumpAndSettle();

    // 提示出现且使用「底部避让」外边距。
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.margin, isNotNull);
    final margin = bar.margin! as EdgeInsets;
    expect(
      margin.bottom,
      closeTo(10 + AppTokens.formBottomActionBarHeight, 0.01),
    );
    expect(find.text('已选择卡面，保存后生效'), findsOneWidget);

    // 黑条底边位于保存按钮顶边之上（取 SnackBar 内最靠下的 Material）。
    final barBottom = find
        .descendant(
          of: find.byType(SnackBar),
          matching: find.byType(Material),
        )
        .evaluate()
        .map((e) => e.renderObject! as RenderBox)
        .map((r) => r.localToGlobal(Offset(0, r.size.height)).dy)
        .reduce((a, b) => a > b ? a : b);
    final saveTop = tester.getRect(find.text('保存')).top;
    expect(barBottom, lessThanOrEqualTo(saveTop + 0.01),
        reason: '提示黑条底边 $barBottom 应在保存按钮顶边 $saveTop 之上');
  });
}
