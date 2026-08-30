import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'csv_parser.dart';

/// Excel 解析结果。
class ExcelParseResult {
  ExcelParseResult({
    required this.rows,
    required this.skippedCount,
    this.headerError,
  });

  /// 解析出的通用行（键：account/type/amount(分)/datetime/note/categoryName/tags）。
  final List<Map<String, String>> rows;

  /// 因类型未知/金额无法解析而跳过的行数。
  final int skippedCount;

  /// 列头缺失提示（缺失可选列时仅提示性，不致命）。
  String? headerError;
}

/// Excel（.xlsx）导入解析器。
///
/// 读取第一个 sheet，首行为列头（支持中文列名与 [kCsvColumns] 一致），
/// 缺失列跳过不致命；日期单元格若为数字则以 Excel 1900 序列号转文本，
/// 金额（元）转分字符串，类型中文（支出/收入/转账/调账）→
/// expense/income/transfer/adjust。xlsx 内部统一 UTF-8，无编码问题。
class ExcelBillParser {
  const ExcelBillParser._();

  static const List<String> _optionalColumns = ['账本', '附件', '标签'];

  static const Map<String, String> _typeToCode = {
    '支出': 'expense',
    '收入': 'income',
    '转账': 'transfer',
    '调账': 'adjust',
  };

  /// 解析 xlsx 字节数据（parseBytes 与 parse 等价，无编码差异）。
  static ExcelParseResult parseBytes(Uint8List bytes) => parse(bytes);

  /// 解析 xlsx：首个 sheet、首行列头、逐行映射。
  static ExcelParseResult parse(Uint8List bytes) {
    Excel? excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (_) {
      return ExcelParseResult(
        rows: const [],
        skippedCount: 0,
        headerError: '无法解析 Excel 文件',
      );
    }
    if (excel.tables.isEmpty) {
      return ExcelParseResult(
        rows: const [],
        skippedCount: 0,
        headerError: '工作簿为空或无工作表',
      );
    }
    final sheet = excel.tables[excel.tables.keys.first]!;
    if (sheet.maxRows == 0) {
      return ExcelParseResult(
        rows: const [],
        skippedCount: 0,
        headerError: '工作表为空',
      );
    }

    final headerRow = sheet.row(0);
    final header = [for (final c in headerRow) _cellText(c).trim()];
    if (header.isEmpty || header.every((h) => h.isEmpty)) {
      return ExcelParseResult(
        rows: const [],
        skippedCount: 0,
        headerError: '首行为空，未找到列头',
      );
    }

    String? headerError;
    final missing = kCsvColumns.where((c) => !header.contains(c)).toList();
    if (missing.isNotEmpty) {
      final requiredMissing =
          missing.where((c) => !_optionalColumns.contains(c)).toList();
      headerError = requiredMissing.isEmpty
          ? '列头不匹配（仅缺失可选列 ${missing.join('/')}，可继续导入）'
          : '列头不匹配（缺失 ${requiredMissing.join('/')}）';
    }

    final colIndex = {for (final c in kCsvColumns) c: header.indexOf(c)};

    final rows = <Map<String, String>>[];
    var skippedCount = 0;
    for (var r = 1; r < sheet.maxRows; r++) {
      final row = sheet.row(r);
      if (_isEmptyRow(row)) continue;

      final raw = <String, String>{};
      for (final col in kCsvColumns) {
        final ci = colIndex[col]!;
        raw[col] = ci >= 0 && ci < row.length ? _cellText(row[ci]).trim() : '';
      }

      final typeCode = _typeToCode[raw['类型'] ?? ''];
      if (typeCode == null) {
        skippedCount++;
        continue;
      }
      final fen = _yuanToFen(raw['金额(元)'] ?? '');
      if (fen == null || fen <= 0) {
        skippedCount++;
        continue;
      }

      rows.add({
        'account': raw['账户'] ?? '',
        'type': typeCode,
        'amount': '$fen',
        'datetime': _toDateText(raw['日期'] ?? ''),
        'categoryName': raw['分类'] ?? '',
        'note': raw['备注'] ?? '',
        'tags': raw['标签'] ?? '',
      });
    }
    return ExcelParseResult(
      rows: rows,
      skippedCount: skippedCount,
      headerError: headerError,
    );
  }

  /// 单元格值转文本：Text→text、Int/Double→toString、DateTimeCellValue 日期→yyyy-MM-dd。
  static String _cellText(Data? cell) {
    final value = cell?.value;
    if (value == null) return '';
    if (value is TextCellValue) return value.value.text ?? '';
    if (value is IntCellValue) return '${value.value}';
    if (value is DoubleCellValue) {
      final d = value.value;
      return d == d.roundToDouble() ? d.toStringAsFixed(0) : '$d';
    }
    if (value is DateTimeCellValue) {
      return _dateText(value.year, value.month, value.day);
    }
    return '$value';
  }

  /// 日期列文本处理：dart DateTime ISO 串（yyyy-MM-ddTHH:mm:ss...）截取日期；
  /// 数字（Excel 1900 序列号）转日期；其余原样返回。
  static String _toDateText(String text) {
    final t = text.trim();
    if (RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(t)) return t.substring(0, 10);
    final serial = double.tryParse(t.replaceAll(',', ''));
    if (serial == null || serial <= 0) return t;
    final date = DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
    return _dateText(date.year, date.month, date.day);
  }

  static String _dateText(int year, int month, int day) {
    return '${year.toString().padLeft(4, '0')}-'
        '${month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}';
  }

  /// 金额（元）→ 分 int：剥千分位逗号后转 double 再 ×100，无法解析返回 null。
  static int? _yuanToFen(String text) {
    final value = double.tryParse(text.replaceAll(',', '').trim());
    if (value == null) return null;
    return (value * 100).round();
  }

  static bool _isEmptyRow(List<Data?> row) {
    if (row.isEmpty) return true;
    for (final cell in row) {
      if (_cellText(cell).trim().isNotEmpty) return false;
    }
    return true;
  }
}