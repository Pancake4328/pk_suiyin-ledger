import 'dart:typed_data';

import 'package:bookkeeping_app/src/features/import_export/excel_parser.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

CellValue _cell(Object value) {
  if (value is CellValue) return value;
  if (value is int) return IntCellValue(value);
  if (value is String) return TextCellValue(value);
  throw StateError('unsupported cell value: $value');
}

Uint8List _buildXlsx(List<List<Object>> rows) {
  final excel = Excel.createExcel();
  final sheet = excel.tables[excel.tables.keys.first]!;
  for (final row in rows) {
    sheet.appendRow([for (final v in row) _cell(v)]);
  }
  return Uint8List.fromList(excel.encode()!);
}

void main() {
  group('Excel 账单导入解析（M3.6）', () {
    test('首 sheet 解析 + 列头映射 + 类型中文映射 + 缺可选列不阻断', () {
      final bytes = _buildXlsx([
        ['账户', '类型', '分类', '标签', '金额(元)', '日期', '备注'],
        ['现金', '支出', '餐饮', '|', '150.00', '2026-08-15', '中午吃饭'],
        ['银行', '收入', '工资', '|', '8000.00', '2026-08-16', '月薪'],
      ]);
      final result = ExcelBillParser.parse(bytes);

      expect(result.headerError, contains('可继续导入'));
      expect(result.rows, hasLength(2));
      expect(result.skippedCount, 0);

      final expenseRow = result.rows[0];
      expect(expenseRow['account'], '现金');
      expect(expenseRow['type'], 'expense');
      expect(expenseRow['amount'], '15000');
      expect(expenseRow['datetime'], '2026-08-15');
      expect(expenseRow['categoryName'], '餐饮');
      expect(expenseRow['note'], '中午吃饭');

      final incomeRow = result.rows[1];
      expect(incomeRow['account'], '银行');
      expect(incomeRow['type'], 'income');
      expect(incomeRow['amount'], '800000');
      expect(incomeRow['datetime'], '2026-08-16');
      expect(incomeRow['categoryName'], '工资');
      expect(incomeRow['note'], '月薪');
    });

    test('日期单元格为 Excel 数字序列（1900）→ 转文本 yyyy-MM-dd', () {
      final serial =
          DateTime(2026, 8, 15).difference(DateTime(1899, 12, 30)).inDays;
      final bytes = _buildXlsx([
        ['账户', '类型', '分类', '金额(元)', '日期', '备注'],
        ['现金', '支出', '餐饮', '150.00', serial, '数字日期'],
      ]);
      final result = ExcelBillParser.parse(bytes);
      expect(result.headerError, contains('可继续导入'));
      expect(result.skippedCount, 0);
      expect(result.rows.first['datetime'], '2026-08-15');
    });

    test('日期单元格为 Excel DateTime 值 → 转文本 yyyy-MM-dd', () {
      final dateX = DateTime(2026, 8, 15);
      final bytes = _buildXlsx([
        ['账户', '类型', '分类', '金额(元)', '日期', '备注'],
        ['现金', '支出', '餐饮', '150.00',
          DateTimeCellValue(
            year: dateX.year,
            month: dateX.month,
            day: dateX.day,
            hour: dateX.hour,
            minute: dateX.minute,
          ), 'DT'],
      ]);
      final result = ExcelBillParser.parse(bytes);
      expect(result.skippedCount, 0);
      expect(result.rows.first['datetime'], '2026-08-15');
    });

    test('列头乱写 → headerError 非空且无行可导入', () {
      final bytes = _buildXlsx([
        ['随便', '乱写', '不匹配'],
        ['现金', '支出', '150'],
      ]);
      final result = ExcelBillParser.parse(bytes);
      expect(result.headerError, isNotNull);
      expect(result.skippedCount, 1);
      expect(result.rows, isEmpty);
    });

    test('缺必选列（类型）→ headerError 致命提示，行跳过', () {
      final bytes = _buildXlsx([
        ['账户', '分类', '金额(元)', '日期'],
        ['现金', '餐饮', '10.00', '2026-08-15'],
      ]);
      final result = ExcelBillParser.parse(bytes);
      expect(result.headerError, isNotNull);
      expect(result.headerError, isNot(contains('可继续导入')));
      expect(result.skippedCount, 1);
      expect(result.rows, isEmpty);
    });
  });
}