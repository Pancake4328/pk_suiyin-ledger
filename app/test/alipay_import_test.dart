import 'dart:convert';
import 'dart:typed_data';

import 'package:bookkeeping_app/src/features/import_export/alipay_parser.dart';
import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('支付宝导入解析（M3.4）', () {
    test('UTF-8 支付宝 CSV：BOM 剥除 + 字段映射 + 方向映射', () {
      final content = '\uFEFF交易时间,交易分类,交易对方,商品说明,收/支,金额,支付方式,交易状态,备注\n'
          '2026-08-15 12:00:00,餐饮,张三,午餐,支出,12.00,微信,交易成功,\n'
          '2026-08-16 09:00:00,工资,公司,月薪,收入,5000.00,银行,交易成功,\n'
          '2026-08-17 10:00:00,转账,李四,红包,不计收支,0.01,微信,交易成功,\n';
      final result = AlipayParser.parse(content);

      expect(result.headerError, isNull);
      expect(result.rows, hasLength(2));
      expect(result.skippedCount, 1);

      final expenseRow = result.rows[0];
      expect(expenseRow['account'], '张三');
      expect(expenseRow['type'], 'expense');
      expect(expenseRow['amount'], '1200');
      expect(expenseRow['datetime'], '2026-08-15 12:00:00');
      expect(expenseRow['categoryName'], '餐饮');
      expect(expenseRow['note'], '');

      final incomeRow = result.rows[1];
      expect(incomeRow['account'], '公司');
      expect(incomeRow['type'], 'income');
      expect(incomeRow['amount'], '500000');
      expect(incomeRow['datetime'], '2026-08-16 09:00:00');
      expect(incomeRow['categoryName'], '工资');
    });

    test('GBK 编码：parseBytes 正确回退解码', () {
      final bytes = Uint8List.fromList(gbk.encode(
        '交易时间,收/支,金额\n2026-08-01 10:00:00,支出,10.00\n',
      ));
      expect(utf8.decode(bytes, allowMalformed: true), contains('\uFFFD'));

      final result = AlipayParser.parseBytes(bytes);
      expect(result.rows, hasLength(1));
      expect(result.skippedCount, 0);
      expect(result.rows.first['account'], '');
      expect(result.rows.first['type'], 'expense');
      expect(result.rows.first['amount'], '1000');
      expect(result.rows.first['datetime'], '2026-08-01 10:00:00');
    });

    test('金额清理：剥 ¥ 与千分位逗号 + 负号取绝对值', () {
      final content = '交易时间,收/支,金额\n'
          '2026-08-01 10:00:00,支出,¥12.00\n'
          '2026-08-02 10:00:00,支出,-12.00\n'
          '2026-08-03 10:00:00,支出,1,234.56\n';
      final result = AlipayParser.parse(content);

      expect(result.rows, hasLength(3));
      expect(result.rows[0]['amount'], '1200');
      expect(result.rows[1]['amount'], '1200');
      expect(result.rows[2]['amount'], '123456');
    });

    test('缺可选列（无交易对方/商品说明）→ 仍解析成功，account 空', () {
      final content = '交易时间,收/支,金额\n'
          '2026-08-01 10:00:00,支出,10.00\n';
      final result = AlipayParser.parse(content);

      expect(result.headerError, isNull);
      expect(result.rows, hasLength(1));
      expect(result.skippedCount, 0);
      expect(result.rows.first['account'], '');
      expect(result.rows.first['type'], 'expense');
      expect(result.rows.first['amount'], '1000');
    });

    test('UTF-8 字节 + BOM：parseBytes 直接读取', () {
      final bytes = Uint8List.fromList(utf8.encode(
        '\uFEFF交易时间,收/支,金额\n2026-08-05 08:00:00,收入,100.00\n',
      ));
      final result = AlipayParser.parseBytes(bytes);
      expect(result.rows, hasLength(1));
      expect(result.rows.first['type'], 'income');
      expect(result.rows.first['amount'], '10000');
    });
  });
}