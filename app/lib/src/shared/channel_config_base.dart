/// 渠道相关配置的通用结构（二十五期 F6，决策 D7 的推广）。
///
/// 与更新日志同机制：三份源文件 `channel_config_<channel>.dart` + 生效文件
/// `channel_config.dart`（由 `release_channel.sh` 构建前复制）。
/// 任何「按渠道不同」的配置（显示名 / 渠道专属开关等）都放这里，
/// 以后新增照此办理，详见 `doc/01-规范与流程/渠道配置与更新日志切换.md`。
library;

/// 单渠道配置项。
class ChannelConfig {
  const ChannelConfig({
    required this.channel,
    required this.displayName,
    required this.badge,
    this.enableExperimentalFeatures = false,
  });

  /// 渠道标识：alpha / beta / prod。
  final String channel;

  /// 应用显示名。
  final String displayName;

  /// 界面内渠道短标（正式版为空串）。
  final String badge;

  /// 是否开放渠道专属（实验性）功能开关。
  final bool enableExperimentalFeatures;
}
