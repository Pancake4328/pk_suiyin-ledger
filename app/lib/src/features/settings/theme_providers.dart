import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 内置主题配色（十一期 R5）：仅浅色主题，8 套 seed 色。
class ThemePreset {
  const ThemePreset({
    required this.key,
    required this.name,
    required this.color,
  });

  final String key;
  final String name;
  final Color color;
}

/// 内置 8 套配色。
const List<ThemePreset> kThemePresets = [
  ThemePreset(key: 'teal', name: '青', color: Colors.teal),
  ThemePreset(key: 'blue', name: '蓝', color: Colors.blue),
  ThemePreset(key: 'purple', name: '紫', color: Colors.purple),
  ThemePreset(key: 'green', name: '绿', color: Colors.green),
  ThemePreset(key: 'orange', name: '橙', color: Colors.orange),
  ThemePreset(key: 'pink', name: '粉', color: Colors.pink),
  ThemePreset(key: 'indigo', name: '靛', color: Colors.indigo),
  ThemePreset(key: 'brown', name: '棕', color: Colors.brown),
];

/// 当前主题配色 key（持久化于 SharedPreferences，默认 teal）。
class ThemeSeedController extends Notifier<String> {
  static const String prefKey = 'theme_seed';

  @override
  String build() {
    _restore();
    return kThemePresets.first.key;
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getString(prefKey);
    if (key != null && kThemePresets.any((p) => p.key == key)) {
      state = key;
    }
  }

  /// 选择配色：即时生效 + 持久化。
  Future<void> select(String key) async {
    if (!kThemePresets.any((p) => p.key == key)) return;
    state = key;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefKey, key);
  }
}

final themeSeedProvider =
    NotifierProvider<ThemeSeedController, String>(ThemeSeedController.new);

/// 由 key 取 seed 色（未匹配时回落首套）。
Color themeSeedColor(String key) => kThemePresets
    .firstWhere((p) => p.key == key, orElse: () => kThemePresets.first)
    .color;
