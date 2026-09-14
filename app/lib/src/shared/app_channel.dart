import 'package:flutter/material.dart';

/// 发布渠道：alpha（内测版）/ beta（公测版）/ prod（正式版）。
///
/// 由构建命令注入，例如 `--dart-define=APP_CHANNEL=alpha`；
/// 未注入时默认为 prod（正式版）。
///
/// 三个渠道是**相互独立的 App**：Android 侧通过 Gradle flavor 追加
/// applicationId 后缀（.alpha / .beta / 无），安装互不覆盖。
/// 应用显示名与 Android 侧 resValue app_name 保持一致。
class AppChannel {
  const AppChannel._();

  /// 渠道标识：alpha / beta / prod
  static const String name =
      String.fromEnvironment('APP_CHANNEL', defaultValue: 'prod');

  static bool get isAlpha => name == 'alpha';

  static bool get isBeta => name == 'beta';

  static bool get isProd => name == 'prod';

  /// 应用显示名（与 Android resValue app_name 对应）
  static String get appName => switch (name) {
        'alpha' => '碎银本-alpha',
        'beta' => '碎银本-beta',
        _ => '碎银本',
      };

  /// 渠道短标（用于界面内小徽标，正式版返回空串）
  static String get badge => isProd ? '' : name;

  /// 应用内标题栏/关于页使用的标题（正式版不带后缀）
  static String get title => appName;

  /// 供 MaterialApp 使用的品牌色种子（后续可按渠道微调，目前统一）
  static Color seedFallback() => const Color(0xFF14B8A6);
}
