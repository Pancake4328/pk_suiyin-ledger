import 'dart:convert';
import 'dart:typed_data';

import 'package:bookkeeping_app/src/features/import_export/wechat_parser.dart';
import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('微信账单导入解析（M3.5）', () {
    test('说明行跳过 + 字段映射 + 方向映射 + 商品并入备注', () {
      const content = '微信支付账单明细\n'
          '导出时间：2026-08-30 10:00\n'
          '交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注\n'
          '2026-08-15 12:00:00,商户消费,全家便利店,牛奶,支出,¥12.00,微信支付,已支付,,,早餐\n'
          '2026-08-16 09:00:00,转账,张三,红包,收入,200.00,微信支付,已收款,,,\n'
          '2026-08-17 10:00:00,充值,支付宝,话费,不计收支,50.00,微信支付,已支付,,,\n';
      final result = WechatBillParser.parse(content);

      expect(result.headerError, isNull);
      expect(result.rows, hasLength(2));
      expect(result.skippedCount, 1);

      final expenseRow = result.rows[0];
      expect(expenseRow['account'], '全家便利店');
      expect(expenseRow['type'], 'expense');
      expect(expenseRow['amount'], '1200');
      expect(expenseRow['datetime'], '2026-08-15 12:00:00');
      expect(expenseRow['categoryName'], '商户消费');
      expect(expenseRow['note'], contains('早餐'));

      final incomeRow = result.rows[1];
      expect(incomeRow['account'], '张三');
      expect(incomeRow['type'], 'income');
      expect(incomeRow['amount'], '20000');
      expect(incomeRow['datetime'], '2026-08-16 09:00:00');
    });

    test('GBK 编码：parseBytes 正确回退解码（说明行跳过）', () {
      final bytes = Uint8List.fromList(gbk.encode(
        '微信支付账单明细\n交易时间,收/支,金额(元)\n2026-08-01 10:00:00,支出,10.00\n',
      ));
      expect(utf8.decode(bytes, allowMalformed: true), contains('\uFFFD'));

      final result = WechatBillParser.parseBytes(bytes);
      expect(result.rows, hasLength(1));
      expect(result.skippedCount, 0);
      expect(result.rows.first['account'], '');
      expect(result.rows.first['type'], 'expense');
      expect(result.rows.first['amount'], '1000');
      expect(result.rows.first['datetime'], '2026-08-01 10:00:00');
    });

    test('缺可选列（无商品/支付方式）→ 成功解析，note 只含备注', () {
      const content = '交易时间,收/支,金额(元)\n'
          '2026-08-01 10:00:00,支出,10.00\n'
          '2026-08-02 10:00:00,收入,20.00,备注\n';
      final result = WechatBillParser.parse(content);

      expect(result.headerError, isNull);
      expect(result.rows, hasLength(2));
      expect(result.skippedCount, 0);
      expect(result.rows[0]['note'], '');
      expect(result.rows[1]['amount'], '2000');
    });
  });
}