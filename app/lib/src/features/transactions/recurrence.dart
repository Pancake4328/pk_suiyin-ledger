import 'dart:convert';

/// 重复记账规则模型。recurrence 列存 JSON 字符串：
/// {"freq":..,"day":..,"enabled":true,"auto":false}。
/// - freq: daily(每天) | monthly(月) | weekly(周) | yearly(年)
/// - day 语义由 freq 决定：
///   - daily 固定为 0（不参与计算）
///   - monthly/yearly 目标月内日（1-31）
///   - weekly 星期几（1-7，周一=1，与 Dart DateTime.weekday 一致）
///   - yearly 为 月*100+日（如 815=8月15日，229=2月29日）
/// - auto: 是否在进入 App 时自动补齐到期记录。
///   缺省为 false：旧数据/缺字段一律视为关闭，避免升级后老规则突然自动生成。
/// 非法 freq 视为 null。
class Recurrence {
  const Recurrence({
    required this.freq,
    required this.day,
    this.enabled = true,
    this.auto = false,
  });

  final String freq;
  final int day;
  final bool enabled;
  final bool auto;

  static const _validFreqs = {'daily', 'monthly', 'weekly', 'yearly'};

  Map<String, dynamic> toJson() =>
      {'freq': freq, 'day': day, 'enabled': enabled, 'auto': auto};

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
      final auto = decoded['auto'] is bool ? decoded['auto'] as bool : false;
      return Recurrence(freq: freq, day: day, enabled: enabled, auto: auto);
    } on FormatException {
      return null;
    }
  }

  static bool _dayValid(String freq, int day) {
    switch (freq) {
      case 'daily':
        return day == 0;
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