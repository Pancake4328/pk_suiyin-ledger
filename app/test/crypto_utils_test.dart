import 'package:flutter_test/flutter_test.dart';

import 'package:bookkeeping_app/src/data/crypto_utils.dart';

void main() {
  group('CryptoUtils AES-256-GCM 加密解密测试', () {
    final cases = ['中国银行信用卡 6222 8888', '1234567890123456', 'a@b#c\$d%^e&f*'];

    test('encrypt -> decrypt 还原一致（中文/数字/含符号）', () {
      for (final plain in cases) {
        final cipher = CryptoUtils.encrypt(plain);
        expect(CryptoUtils.decrypt(cipher), plain);
      }
    });

    test('密文不含明文子串', () {
      for (final plain in cases) {
        expect(CryptoUtils.encrypt(plain).contains(plain), isFalse);
      }
    });

    test('同一明文两次加密密文不同（随机 IV）', () {
      final plain = '6222888877771234';
      expect(CryptoUtils.encrypt(plain), isNot(CryptoUtils.encrypt(plain)));
    });

    test('maskCard 脱敏', () {
      expect(CryptoUtils.maskCard('6222888877771234'), '6222********1234');
      expect(CryptoUtils.maskCard('123456789'), '1234*6789');
      expect(CryptoUtils.maskCard('1234'), '1234');
      expect(CryptoUtils.maskCard('12345678'), '****5678');
    });

    test('格式错误密文 decrypt 抛 FormatException', () {
      expect(() => CryptoUtils.decrypt('only-one-part'), throwsFormatException);
    });
  });
}