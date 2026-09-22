import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/settings/about_screen.dart';
import 'package:suiyin_ledger/src/shared/app_channel.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

/// 二十四期 F3-3：设置域字号防漂移锁。
///
/// - 源扫描：设置域页面不得再写死字号字面量（只允许 AppTokens 令牌；
///   白名单内保留「人头像 emoji / 品牌大字」等特殊大字）。
/// - 渲染：关于页关键文字确用令牌值，品牌大字保留 20。
void main() {
  const settingsFiles = <String>[
    'lib/src/features/settings/settings_screen.dart',
    'lib/src/features/settings/about_screen.dart',
    'lib/src/features/settings/recurrence_management_screen.dart',
    'lib/src/features/settings/balance_check_screen.dart',
    'lib/src/features/settings/backup_page.dart',
  ];

  /// 允许保留的字面量字号（特殊语义文字，已在 F3 回报中列出）。
  const allowedLiterals = <String, Set<num>>{
    'lib/src/features/settings/settings_screen.dart': {20}, // 头像 emoji
    'lib/src/features/settings/about_screen.dart': {20}, // 品牌名
  };

  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  test('设置域页面不再写死字号（仅白名单特殊大字保留）', () {
    final root = appRoot();
    final pattern = RegExp(r'fontSize:\s*([0-9]+(?:\.[0-9]+)?)');
    final offenders = <String>[];
    for (final relative in settingsFiles) {
      final file = File('$root/$relative');
      expect(file.existsSync(), isTrue, reason: '找不到 $relative');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final match = pattern.firstMatch(lines[i]);
        if (match == null) continue;
        final value = num.parse(match.group(1)!);
        final allowed = allowedLiterals[relative] ?? const <num>{};
        if (!allowed.contains(value)) {
          offenders.add('$relative:${i + 1} → fontSize: $value');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: '以下位置仍写死字号，请改用 AppTokens 令牌：\n${offenders.join('\n')}',
    );
  });

  test('白名单特殊大字仍为预期值（头像 emoji / 品牌名 = 20）', () {
    expect(allowedLiterals.values.every((s) => s.contains(20)), isTrue);
  });

  testWidgets('关于页：次级文字使用 fontTileSubtitle，品牌名保留 20',
      (tester) async {
    // 拉高视口，让 ListView 一次性构建全部区块（否则下方区块懒加载不渲染）。
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    await tester.pump();

    // 品牌名与「应用名称」行都会出现，首处为品牌区大字。
    final brand = tester.widget<Text>(find.text(AppChannel.appName).first);
    expect(brand.style!.fontSize, 20, reason: '品牌名为特殊大字，保留 20');

    double sizeOf(String text) =>
        tester.widget<Text>(find.text(text)).style!.fontSize!;

    final versionText =
        tester.widget<Text>(find.textContaining('版本 ').first);
    expect(versionText.style!.fontSize, AppTokens.fontTileSubtitle);
    expect(sizeOf(AboutScreen.repoUrl), AppTokens.fontTileSubtitle);
    expect(
      sizeOf('© 2026 碎银本 · Suiyin Ledger'),
      AppTokens.fontTileSubtitle,
    );
  });
}
