import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:csv/csv.dart';

/// 微信账单解析结果。
class WechatParseResult {
  WechatParseResult({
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

/// 微信「账单」CSV 解析器。
///
/// 支持 UTF-8 与 GBK 编码、BOM 剥除。文件开头可能含 1~2 行说明文字，
/// 逐行找到含「交易时间」的列头之前的行全部跳过（不计入 skippedCount）。
/// 字段映射：交易时间→datetime、交易类型→categoryName、交易对方→account、
/// 收/支→direction、金额(元)→amountRaw、备注→note、商品并入 note（商品-备注）。
/// 方向映射：支出→expense、收入→income、其他（如不计收支）→跳过并计数。
/// 金额清理：剥 ¥、千分位逗号，负号取绝对值，转分（×100 取整）后以字符串返回。
class WechatBillParser {
  const WechatBillParser._();

  /// 微信账单列头 → 通用字段名。
  static const Map<String, String> _columnMap = {
    '交易时间': 'datetime',
    '交易类型': 'categoryName',
    '交易对方': 'account',
    '收/支': 'direction',
    '金额': 'amountRaw',
    '金额(元)': 'amountRaw',
    '备注': 'note',
    '商品': 'product',
  };

  static const Map<String, String> _directionMap = {
    '支出': 'expense',
    '收入': 'income',
  };

  static final RegExp _amountCleanPattern = RegExp(r'[^\d.\-]');

  /// 解析 UTF-8/GBK 字节数据。
  static WechatParseResult parseBytes(Uint8List bytes) {
    final utf8Text = utf8.decode(bytes, allowMalformed: true);
    final content = utf8Text.contains('\uFFFD') ? gbk.decode(bytes) : utf8Text;
    return parse(content);
  }

  /// 解析文本内容（剥 BOM → CSV 解析 → 找列头 → 字段/方向映射 → 金额清理）。
  static WechatParseResult parse(String content) {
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
      return WechatParseResult(rows: const [], skippedCount: 0);
    }

    var headerIndex = -1;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].any((cell) => cell.contains('交易时间'))) {
        headerIndex = i;
        break;
      }
    }
    if (headerIndex < 0) {
      return WechatParseResult(
        rows: const [],
        skippedCount: 0,
        headerError: '未找到列头（行内含「交易时间」）',
      );
    }

    final header = [for (final cell in rows[headerIndex]) cell.trim()];
    final colIndex = <int, String>{};
    for (var c = 0; c < header.length; c++) {
      final mapped = _columnMap[header[c]];
      if (mapped != null) colIndex[c] = mapped;
    }

    final resultRows = <Map<String, String>>[];
    var skippedCount = 0;
    String? headerError;
    for (final key in ['收/支', '金额']) {
      if (!header.contains(key) && !header.contains('金额(元)')) {
        headerError = headerError == null
            ? '列头缺失：$key'
            : '$headerError、$key';
      }
    }

    for (var i = headerIndex + 1; i < rows.length; i++) {
      final cells = rows[i];
      final raw = <String, String>{};
      for (final entry in colIndex.entries) {
        raw[entry.value] =
            entry.key < cells.length ? cells[entry.key].trim() : '';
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
        'note': _joinNote(raw['product'] ?? '', raw['note'] ?? ''),
      });
    }
    return WechatParseResult(
      rows: resultRows,
      skippedCount: skippedCount,
      headerError: headerError,
    );
  }

  /// 商品并入备注：两者均非空时以「商品-备注」合并。
  static String _joinNote(String product, String note) {
    if (product.isEmpty) return note;
    if (note.isEmpty) return product;
    return '$product-$note';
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