/// 内测版（alpha）渠道配置**源文件**。
///
/// ⚠️ App **不要**直接 import 本文件；生效文件是 `channel_config.dart`，
/// 由 `release_channel.sh` 在构建前按渠道复制过去。
library;

import 'channel_config_base.dart';
export 'channel_config_base.dart';

const ChannelConfig kChannelConfig = ChannelConfig(
  channel: 'alpha',
  displayName: '碎银本-alpha',
  badge: 'alpha',
  enableExperimentalFeatures: true,
);
