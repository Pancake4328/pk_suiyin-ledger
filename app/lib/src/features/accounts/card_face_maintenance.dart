import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:image/image.dart' as img;

import '../../data/database.dart';
import 'card_face_encoder.dart';

/// 卡面压缩结果（三十四期 F3 / D5=A）。
class CardFaceMaintenanceResult {
  const CardFaceMaintenanceResult({
    required this.scanned,
    required this.recompressed,
    required this.savedBytes,
  });

  /// 扫描的账户数。
  final int scanned;

  /// 实际被重压的图片张数（卡面 + 横条）。
  final int recompressed;

  /// 释放的字节数（重压后与重压前的差值合计）。
  final int savedBytes;

  bool get changed => recompressed > 0;
}

/// 把库里**已有**的卡面图片重新压成 JPEG（可选操作、幂等）。
///
/// 背景（三十四期 F3）：三十三期及以前卡面以 PNG 存库，单张 0.8~2 MB；
/// 本期起新设置走 JPEG(=80)。此工具用于把历史大图也收一收，释放空间与备份体积。
class CardFaceMaintenance {
  CardFaceMaintenance(this.db);

  final AppDatabase db;

  /// JPEG 质量（与新设置卡面一致）。
  static const int jpegQuality = cardFaceJpegQuality;

  /// 单张卡面目标上限（字节）。
  static const int targetMaxBytes = cardFaceTargetMaxBytes;

  /// 卡面最大宽度（超过则等比缩小，尺寸口径与 [cardFaceOutputHeight] 一致）。
  static const int maxWidth = 1088;

  Future<CardFaceMaintenanceResult> recompressAll() async {
    final accounts = await (db.select(db.accounts)).get();
    var recompressed = 0;
    var saved = 0;
    for (final account in accounts) {
      final face = _recompress(account.cardFace);
      final strip = _recompress(account.cardFaceStrip);
      if (face == null && strip == null) continue;
      await (db.update(db.accounts)..where((t) => t.id.equals(account.id)))
          .write(AccountsCompanion(
        cardFace: face == null ? const Value.absent() : Value(face),
        cardFaceStrip: strip == null ? const Value.absent() : Value(strip),
      ));
      if (face != null) {
        recompressed++;
        saved += (account.cardFace?.length ?? 0) - face.length;
      }
      if (strip != null) {
        recompressed++;
        saved += (account.cardFaceStrip?.length ?? 0) - strip.length;
      }
    }
    return CardFaceMaintenanceResult(
      scanned: accounts.length,
      recompressed: recompressed,
      savedBytes: saved,
    );
  }

  /// 单张重压：已是"小 JPEG"则跳过；解不出来（损坏）也跳过，避免误删数据。
  Uint8List? _recompress(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    if (_isJpeg(bytes) && bytes.length <= targetMaxBytes) return null;
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } catch (_) {
      decoded = null; // 损坏 / 非图片：保持原样
    }
    if (decoded == null) return null;
    final scaled = decoded.width > maxWidth
        ? img.copyResize(decoded, width: maxWidth, interpolation: img.Interpolation.average)
        : decoded;
    final out = encodeCardFaceJpeg(scaled, quality: jpegQuality);
    return out.length < bytes.length ? out : null;
  }

  static bool _isJpeg(Uint8List bytes) =>
      bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
}
