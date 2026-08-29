import 'package:intl/intl.dart';

/// 分 → 元金额字符串，如 123456 → ¥1,234.56。
/// 负值符号由调用方负责前缀拼接。
String formatFen(int fen) {
  final yuan = fen / 100;
  return '¥${NumberFormat('#,##0.00', 'en_US').format(yuan)}';
}