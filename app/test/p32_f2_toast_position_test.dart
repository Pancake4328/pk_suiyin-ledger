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
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import 'support/render_helper.dart';

/// 三十二期 F2 渲染核验输出目录（不用 /tmp）。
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

  /// 选择卡面返回结果的注入桩（避免真实选图/裁剪）。
  AccountFormScreen formWithInjectedCrop(Uint8List face) => AccountFormScreen(
        pickCardFaceBytes: () async => face,
        cropCardFaces: (context, bytes) async => CardFaceCropResult(
          cardFace: face,
          cardFaceStrip: face,
          cardFaceOpacity: 50,
        ),
      );

  testWidgets('选择卡面提示上抬到保存按钮之上（不与按钮相交）', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final face = await pngBytes(tester);
    await tester.pumpWidget(harness(formWithInjectedCrop(face)));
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

  // 同类页面排查（I2 顺带）：固定底部操作条 = `AppScaffold(bottom:)`。
  // 全站排查结论：仅「账户表单」与「卡面裁剪页」两页有固定底部按钮条；
  // 其余页面要么无底部按钮（保存按钮在滚动内容里，如记一笔/编辑流水/预算编辑），
  // 要么底部是 `bottomNavigationBar`（主壳，浮动提示由 Scaffold 自动避让）。
  group('p32-F2 同类页面排查', () {
    String appRoot() {
      if (File('pubspec.yaml').existsSync()) return '.';
      if (File('app/pubspec.yaml').existsSync()) return 'app';
      return '.';
    }

    test('固定底部按钮条页面恰好为账户表单/裁剪页，且其提示均传 bottomInset', () {
      final root = appRoot();
      final dir = Directory('$root/lib/src/features');
      expect(dir.existsSync(), isTrue);

      // `AppScaffold(... bottom: <标识符/构造>...)`：值必须以字母开头（排除
      // 普通 `bottom: 11` 这类 padding/margin），且出现在调用后 400 字符内。
      final pattern = RegExp(r'AppScaffold\([\s\S]{0,400}?\bbottom:\s*_?[A-Za-z]');
      final fixedBottom = <String>[];
      for (final e in dir.listSync(recursive: true)) {
        if (e is! File || !e.path.endsWith('.dart')) continue;
        if (pattern.hasMatch(e.readAsStringSync())) {
          fixedBottom.add(e.path.substring('$root/lib/src/features/'.length));
        }
      }

      expect(
        fixedBottom.toSet(),
        {
          'accounts/account_form_screen.dart',
          'accounts/card_face_crop_screen.dart',
        },
        reason: '底部固定按钮页清单变化：$fixedBottom（若新增需同步接入 bottomInset）',
      );

      for (final rel in fixedBottom) {
        final src = File('$root/lib/src/features/$rel').readAsStringSync();
        expect(
          src.contains('bottomInset: AppTokens.formBottomActionBarHeight'),
          isTrue,
          reason: '$rel 有固定底部按钮，页内提示需传 bottomInset 避免遮挡',
        );
      }
    });
  });

  // ★ 渲染核验：提示出现时页面全貌，保存按钮完整可见。
  group('p32-F2 渲染核验 PNG', () {
    testWidgets('账户表单：提示上抬且保存按钮完整可见', (tester) async {
      final face = await pngBytes(tester);
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: formWithInjectedCrop(face),
          ),
        ),
        '$_outDir/p32_f2_account_toast.png',
        size: const Size(420, 820),
        afterPump: () async {
          // 走真实交互：点「卡面图片」→ 注入的裁剪返回 → 触发「已选择卡面」提示。
          await tester.tap(find.text('卡面图片'));
          await tester.pumpAndSettle();
        },
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });
  });
}
