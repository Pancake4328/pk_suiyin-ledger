import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';

/// 敏感字段 AES-256-GCM 加密工具（开发期密钥，调试可解密；二期迁移服务端密钥管理）
class CryptoUtils {
  CryptoUtils._();

  // 开发期密钥（本地单机可信）；二期云同步时改为服务端下发/管理
  static const _devSecret = 'bk-dev-key-2026';

  static Key _key() =>
      Key(Uint8List.fromList(sha256.convert(utf8.encode(_devSecret)).bytes));
  static final Random _rand = Random.secure();

  /// 加密：返回 `base64(iv):base64(cipher+tag)` 格式（GCM 密文含认证标签）
  static String encrypt(String plain) {
    final iv = IV.fromSecureRandom(12); // GCM 推荐 12 字节 IV
    final encrypter = Encrypter(AES(_key(), mode: AESMode.gcm));
    final encrypted = encrypter.encrypt(plain, iv: iv);
    return '${iv.base64}:${encrypted.base64}';
  }

  /// 解密（与 encrypt 对称）；格式非法或密钥不符抛异常
  static String decrypt(String cipher) {
    final parts = cipher.split(':');
    if (parts.length != 2) {
      throw FormatException('密文格式错误: $cipher');
    }
    final iv = IV.fromBase64(parts[0]);
    final encrypter = Encrypter(AES(_key(), mode: AESMode.gcm));
    return encrypter.decrypt64(parts[1], iv: iv);
  }

  /// 展示脱敏：保留前 4 后 4，中间星号（不足 8 位直接显示后 4 位）
  static String maskCard(String plain) {
    if (plain.length <= 4) return plain;
    if (plain.length <= 8) return '*' * (plain.length - 4) + plain.substring(plain.length - 4);
    return plain.substring(0, 4) + '*' * (plain.length - 8) + plain.substring(plain.length - 4);
  }
}