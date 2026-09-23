import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 二十五期 F6：发布脚本 `release_channel.sh` 的关键行为守卫
/// （构建前切换生效文件 + 缺失/为空防错 + 注入渠道号）。
/// 不真正执行脚本（避免依赖 flutter/构建环境），只校验脚本文本的关键契约。
void main() {
  File script() {
    final candidates = [
      File('release_channel.sh'),
      File('../release_channel.sh'),
    ];
    return candidates.firstWhere((f) => f.existsSync(),
        orElse: () => throw StateError('未找到 release_channel.sh'));
  }

  test('脚本存在且切换两个生效文件（更新日志 + 渠道配置）', () {
    final text = script().readAsStringSync();
    expect(text, contains(r'changelog_${CHANNEL}.dart'));
    expect(text, contains(r'channel_config_${CHANNEL}.dart'));
    expect(text, contains('changelog.dart'));
    expect(text, contains('channel_config.dart'));
    // 复制而非删改源文件。
    expect(text, contains('cp --'));
  });

  test('脚本注入 APP_CHANNEL 并做缺失/为空防错', () {
    final text = script().readAsStringSync();
    expect(text, contains('--dart-define=APP_CHANNEL='));
    // 缺失 / 为空 明确报错并中止。
    expect(text, contains('缺少'));
    expect(text, contains('为空'));
    expect(text, contains('exit 1'));
    // 渠道参数校验。
    expect(text, contains('alpha | beta | prod'));
  });
}
