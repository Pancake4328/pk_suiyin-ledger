import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';

void main() {
  group('defaultIconForName（按名称匹配默认账户图标）', () {
    const cases = <String, String>{
      '微信零钱': 'brand:wechat',
      'WeChat': 'brand:wechat',
      'VX 钱包': 'brand:wechat',
      '支付宝': 'brand:alipay',
      'Alipay': 'brand:alipay',
      '淘宝': 'brand:taobao',
      '美团': 'brand:meituan',
      '抖音': 'brand:tiktok',
      '今日头条': 'brand:tiktok',
      '花呗': 'custom:credit_pay',
      '京东白条': 'custom:credit_pay',
      '信用卡': 'custom:card_credit',
      'Credit Card': 'custom:card_credit',
      '现金': 'custom:cash',
      '钱包里的钱': 'custom:cash',
      '花销钱包': 'custom:wallet',
      '钱包': 'custom:wallet',
      '理财': 'custom:invest',
      '基金': 'custom:fund',
      '股票': 'custom:stock',
      '黄金': 'custom:gold',
      '公积金': 'custom:fund_provident',
      '社保': 'custom:social_security',
      '招商银行': 'custom:card_bank',
      '储蓄卡': 'custom:card_bank',
      '借记卡': 'custom:card_bank',
      '随便什么': 'custom:card_bank',
    };

    cases.forEach((name, expected) {
      test('「$name」→ $expected', () {
        expect(defaultIconForName(name), expected);
      });
    });

    test('返回的 key 均在图标目录中注册', () {
      for (final key in cases.values.toSet()) {
        expect(AppIcons.byKey(key), isNotNull, reason: '未注册：$key');
      }
    });
  });
}
