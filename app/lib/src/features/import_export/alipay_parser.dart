import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:csv/csv.dart';

/// 支付宝账单解析结果。
class AlipayParseResult {
  AlipayParseResult({
    required this.rows,
    required this.skippedCount,
    this.headerError,
  });

  /// 解析出的通用行（键：account/type/amount/datetime/categoryName/note）。
  final List<Map<String, String>> rows;

  /// 因方向为「不计收支」或其他无法解析而跳过的行数。
  final int skippedCount;

  /// 列头缺失提示（仅提示性，不影响解析）。
  String? headerError;
}

/// 支付宝账单 CSV 解析器。
///
/// 支持 UTF-8 与 GBK 编码、BOM 剥除。字段映射：
/// 交易时间→datetime、交易分类→categoryName、交易对方→account、
/// 收/支→direction、金额→amountRaw、备注→note；缺列则对应映射跳过。
/// 方向映射：支出→expense、收入→income、其他（如不计收支）→跳过并计数。
/// 金额清理：移除非数字字符（保留 . 与 -），剥 ¥、千分位逗号，负号取绝对值，
/// 转分（×100 取整）后以字符串返回。
class AlipayParser {
  const AlipayParser._();

  /// Alipay 账单列头 → 通用字段名。
  static const Map<String, String> _columnMap = {
    '交易时间': 'datetime',
    '交易分类': 'categoryName',
    '交易对方': 'account',
    '收/支': 'direction',
    '金额': 'amountRaw',
    '备注': 'note',
  };

  static const Map<String, String> _directionMap = {
    '支出': 'expense',
    '收入': 'income',
  };

  static final RegExp _amountCleanPattern = RegExp(r'[^\d.\-]');

  /// 解析 UTF-8/GBK 字节数据。
  static AlipayParseResult parseBytes(Uint8List bytes) {
    final utf8Text = utf8.decode(bytes, allowMalformed: true);
    final content = utf8Text.contains('\uFFFD')
        ? gbk.decode(bytes)
        : utf8Text;
    return parse(content);
  }

  /// 解析文本内容（剥 BOM → CSV 解析 → 字段/方向映射 → 金额清理）。
  static AlipayParseResult parse(String content) {
    var text = content;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    final converted = Csv(
      autoDetect: true,
      dynamicTyping: false,
      skipEmptyLines: true,
    ).decode(text);
    final rows = [
      for (final row in converted)
        if (!_isEmptyRow(row)) [for (final cell in row) '$cell'],
    ];

    if (rows.isEmpty) {
      return AlipayParseResult(rows: const [], skippedCount: 0);
    }

    final header = [for (final cell in rows.first) cell.trim()];
    final colIndex = <int, String>{};
    for (var c = 0; c < header.length; c++) {
      final mapped = _columnMap[header[c]];
      if (mapped != null) colIndex[c] = mapped;
    }

    final resultRows = <Map<String, String>>[];
    var skippedCount = 0;
    String? headerError;
    for (final key in ['收/支', '金额']) {
      if (!header.contains(key)) {
        headerError = headerError == null
            ? '列头缺失：$key'
            : '$headerError、$key';
      }
    }

    for (var i = 1; i < rows.length; i++) {
      final cells = rows[i];
      final raw = <String, String>{};
      for (final entry in colIndex.entries) {
        var value = entry.key < cells.length ? cells[entry.key].trim() : '';
        if (entry.value == 'amountRaw') {
          for (var j = entry.key + 1;
              j < cells.length && _isAmountFragment(cells[j]);
              j++) {
            value += cells[j].trim();
          }
        }
        raw[entry.value] = value;
      }

      final direction = raw['direction'] ?? '';
      final typeCode = _directionMap[direction];
      if (typeCode == null) {
        skippedCount++;
        continue;
      }

      final amountText = _cleanAmount(raw['amountRaw'] ?? '');
      final amount = int.tryParse(amountText);
      if (amount == null || amount <= 0) {
        skippedCount++;
        continue;
      }

      resultRows.add({
        'account': raw['account'] ?? '',
        'type': typeCode,
        'amount': '$amount',
        'datetime': raw['datetime'] ?? '',
        'categoryName': raw['categoryName'] ?? '',
        'note': raw['note'] ?? '',
      });
    }
    return AlipayParseResult(rows: resultRows, skippedCount: skippedCount, headerError: headerError);
  }

  static final RegExp _amountFragmentPattern = RegExp(r'^[\d,.\-]+$');

  static bool _isAmountFragment(String cell) {
    final s = cell.trim();
    return s.isNotEmpty && _amountFragmentPattern.hasMatch(s);
  }

  /// 金额清理：仅保留数字、`.` 与 `-`，负号取绝对值，转分字符串。
  static String _cleanAmount(String text) {
    var value = text.replaceAll(_amountCleanPattern, '');
    if (value.isEmpty) return '';
    final num = double.parse(value).abs();
    return '${(num * 100).round()}';
  }

  static bool _isEmptyRow(List<dynamic> row) {
    if (row.isEmpty) return true;
    for (final cell in row) {
      if ('$cell'.trim().isNotEmpty) return false;
    }
    return true;
  }
}