import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/channel_config.dart' as effective;
import 'package:suiyin_ledger/src/shared/channel_config_alpha.dart' as alpha;
import 'package:suiyin_ledger/src/shared/channel_config_base.dart';
import 'package:suiyin_ledger/src/shared/channel_config_beta.dart' as beta;
import 'package:suiyin_ledger/src/shared/channel_config_prod.dart' as prod;

/// 二十五期 F6：渠道配置（channel_config）三文件机制与可见性规则。
void main() {
  final sources = <String, ChannelConfig>{
    'alpha': alpha.kChannelConfig,
    'beta': beta.kChannelConfig,
    'prod': prod.kChannelConfig,
  };

  test('三份源文件的渠道标识/显示名/短标正确', () {
    expect(alpha.kChannelConfig.channel, 'alpha');
    expect(alpha.kChannelConfig.displayName, '碎银本-alpha');
    expect(alpha.kChannelConfig.badge, 'alpha');

    expect(beta.kChannelConfig.channel, 'beta');
    expect(beta.kChannelConfig.displayName, '碎银本-beta');
    expect(beta.kChannelConfig.badge, 'beta');

    expect(prod.kChannelConfig.channel, 'prod');
    expect(prod.kChannelConfig.displayName, '碎银本');
    expect(prod.kChannelConfig.badge, '');
  });

  test('渠道专属开关：仅内测开启实验性功能', () {
    expect(alpha.kChannelConfig.enableExperimentalFeatures, isTrue);
    expect(beta.kChannelConfig.enableExperimentalFeatures, isFalse);
    expect(prod.kChannelConfig.enableExperimentalFeatures, isFalse);
  });

  test('生效文件 channel_config.dart 与某渠道源文件一致（由脚本切换）', () {
    final c = effective.kChannelConfig;
    expect(sources.containsKey(c.channel), isTrue, reason: '未知渠道 ${c.channel}');
    final src = sources[c.channel]!;
    expect(c.displayName, src.displayName);
    expect(c.badge, src.badge);
    expect(c.enableExperimentalFeatures, src.enableExperimentalFeatures);
  });
}
