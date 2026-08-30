import 'dart:convert';

/// 重复记账规则模型。recurrence 列存 JSON 字符串：{"freq":..,"day":..,"enabled":true}。
/// - freq: monthly(月) | weekly(周) | yearly(年)
/// - day 语义由 freq 决定：
///   - monthly/yearly 目标月内日（1-31）
///   - weekly 星期几（1-7，周一=1，与 Dart DateTime.weekday 一致）
///   - yearly 为 月*100+日（如 815=8月15日，229=2月29日）
/// daily 不提供；非法 freq 视为 null。
class Recurrence {
  const Recurrence({
    required this.freq,
    required this.day,
    this.enabled = true,
  });

  final String freq;
  final int day;
  final bool enabled;

  static const _validFreqs = {'monthly', 'weekly', 'yearly'};

  Map<String, dynamic> toJson() =>
      {'freq': freq, 'day': day, 'enabled': enabled};

  /// 解析失败/未设置/非法频次 → null。
  static Recurrence? fromJson(String? json) {
    if (json == null || json.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final freq = decoded['freq'];
      final day = decoded['day'];
      if (freq is! String || !_validFreqs.contains(freq)) {
        return null;
      }
      if (day is! int || !_dayValid(freq, day)) {
        return null;
      }
      final enabled = decoded['enabled'] is bool ? decoded['enabled'] as bool : true;
      return Recurrence(freq: freq, day: day, enabled: enabled);
    } on FormatException {
      return null;
    }
  }

  static bool _dayValid(String freq, int day) {
    switch (freq) {
      case 'weekly':
        return day >= 1 && day <= 7;
      case 'monthly':
        return day >= 1 && day <= 31;
      case 'yearly':
        return day >= 101 && day <= 1231;
      default:
        return false;
    }
  }
}