import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart'
    show cardFaceAspectRatio;
import 'package:suiyin_ledger/src/features/accounts/card_face_maintenance.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 三十四期 F3（技术债 2）：卡面由 PNG 改存 JPEG（质量 80、≤250KB），
/// 并提供「压缩已有卡面」的可选维护动作（D5=A）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  bool isJpeg(Uint8List b) => b.length > 2 && b[0] == 0xFF && b[1] == 0xD8;

  /// 生成"照片式"噪声 PNG（JPEG 最坏情况：高频细节，体积最大）。
  Uint8List noisePng({int w = 1088, int h = 680}) {
    final image = img.Image(width: w, height: h);
    var seed = 12345;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        image.setPixelRgba(x, y, seed & 0xFF, (seed >> 8) & 0xFF, (seed >> 16) & 0xFF, 255);
      }
    }
    return Uint8List.fromList(img.encodePng(image));
  }

  group('维护动作：已有 PNG 卡面重压为 JPEG', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;
    late int accountId;
    late Uint8List bigPng;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      await db.delete(db.accounts).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
      container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      await container.read(authControllerProvider.notifier).register('f3', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      journalId = journals.currentJournalId!;
      bigPng = noisePng();
      accountId = await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              journalId: journalId,
              name: '招行',
              type: 'savings',
              initialBalance: const Value(100000),
              cardFace: Value(bigPng),
              cardFaceStrip: Value(noisePng(w: 800, h: 200)),
            ),
          );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('PNG 噪声卡面 → JPEG，体积显著下降且在 250KB 以内', () async {
      expect(bigPng.length, greaterThan(400 * 1024), reason: '构造的 PNG 应足够大');

      final result = await CardFaceMaintenance(db).recompressAll();
      expect(result.recompressed, 2, reason: '卡面 + 横条各一张');
      expect(result.savedBytes, greaterThan(0));

      final row = await (db.select(db.accounts)..where((t) => t.id.equals(accountId))).getSingle();
      final face = row.cardFace!;
      expect(isJpeg(face), isTrue, reason: '应转为 JPEG');
      expect(face.length, lessThanOrEqualTo(CardFaceMaintenance.targetMaxBytes),
          reason: '单张卡面应 ≤250KB（噪声最坏情况）');
      expect(face.length, lessThan(bigPng.length), reason: '应比原 PNG 小');
      expect(isJpeg(row.cardFaceStrip!), isTrue);
    });

    test('幂等：已是小 JPEG 时再跑不产生改动', () async {
      final maintenance = CardFaceMaintenance(db);
      await maintenance.recompressAll();
      final second = await maintenance.recompressAll();
      expect(second.recompressed, 0);
      expect(second.savedBytes, 0);
    });

    test('损坏字节不误删：解不出来时保持原样', () async {
      final broken = Uint8List.fromList([1, 2, 3, 4, 5]);
      await (db.update(db.accounts)..where((t) => t.id.equals(accountId))).write(
        AccountsCompanion(cardFace: Value(broken), cardFaceStrip: const Value.absent()),
      );
      await CardFaceMaintenance(db).recompressAll();
      final row = await (db.select(db.accounts)..where((t) => t.id.equals(accountId))).getSingle();
      expect(row.cardFace, broken, reason: '无法解码的字节应原样保留');
    });

    test('兼容：旧 PNG 卡面与 JPEG 卡面都能被解码渲染', () async {
      final png = noisePng(w: 64, h: 40);
      final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 64, height: 40)));
      for (final bytes in [png, jpeg]) {
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 64);
        frame.image.dispose();
        codec.dispose();
      }
    });
  });

  group('裁剪输出：JPEG 格式与尺寸不变', () {
    testWidgets('cropViewportToJpeg 输出 JPEG，尺寸/比例与旧口径一致', (tester) async {
      late Uint8List out;
      final source = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 400, 400),
          Paint()..color = const Color(0xFF3366CC),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(400, 400);
        picture.dispose();
        return image;
      });

      await tester.runAsync(() async {
        out = await cropViewportToJpeg(
          source: source!,
          frameSize: const Size(400, 400),
          transform: Matrix4.identity(),
        );
      });

      expect(isJpeg(out), isTrue);
      final decoded = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(out);
        final frame = await codec.getNextFrame();
        codec.dispose();
        return frame.image;
      });
      expect(decoded!.height, cardFaceOutputHeight);
      expect(decoded.width, (cardFaceOutputHeight * cardFaceAspectRatio).round());
      decoded.dispose();
      source!.dispose();
    });
  });
}
