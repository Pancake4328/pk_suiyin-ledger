import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../data/changelog.dart';
import '../../shared/app_channel.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';

/// 版本信息 / 更新日志页（二十四期 I6）：
/// 顶部显示当前版本 + build + 渠道；下方按版本倒序列出各期「新增 / 修复」。
/// 数据来自内置常量表 [kChangelog]（离线可用，无网络依赖）。
class VersionInfoScreen extends StatefulWidget {
  const VersionInfoScreen({super.key, this.versionOverride, this.buildOverride});

  /// 测试用：直接指定版本 / 构建号，跳过 `package_info_plus`。
  final String? versionOverride;
  final String? buildOverride;

  @override
  State<VersionInfoScreen> createState() => _VersionInfoScreenState();
}

class _VersionInfoScreenState extends State<VersionInfoScreen> {
  String _version = '—';
  String _build = '—';

  @override
  void initState() {
    super.initState();
    if (widget.versionOverride != null) {
      _version = widget.versionOverride!;
      _build = widget.buildOverride ?? '—';
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version.isEmpty ? '—' : info.version;
        _build = info.buildNumber.isEmpty ? '—' : info.buildNumber;
      });
    } catch (_) {
      // 读取失败时保持占位符。
    }
  }

  String _channelLabel(String channel) => switch (channel) {
        'alpha' => '内测版',
        'beta' => '公测版',
        _ => '正式版',
      };

  String get _currentChannelLabel => switch (AppChannel.name) {
        'alpha' => '内测版',
        'beta' => '公测版',
        _ => '正式版',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('版本信息')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          4,
          AppTokens.gapPage,
          24,
        ),
        children: [
          SectionCard(
            title: '当前版本',
            child: Column(
              children: [
                SoftListTile(
                  dense: true,
                  icon: Icons.tag,
                  title: '版本号',
                  trailingText: 'v$_version',
                ),
                SoftListTile(
                  dense: true,
                  icon: Icons.build_outlined,
                  title: '构建号',
                  trailingText: _build,
                ),
                SoftListTile(
                  dense: true,
                  icon: Icons.layers_outlined,
                  title: '发布渠道',
                  trailingText: _currentChannelLabel,
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              '更新日志',
              style: TextStyle(
                fontSize: AppTokens.fontGroupTitle,
                fontWeight: FontWeight.w600,
                color: AppTokens.textSecondary,
              ),
            ),
          ),
          for (final release in kChangelog)
            _releaseCard(release, isCurrent: release.version == _version),
        ],
      ),
    );
  }

  Widget _releaseCard(ReleaseNote release, {required bool isCurrent}) {
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'v${release.version} · ${_channelLabel(release.channel)} · ${release.date}',
      action: isCurrent
          ? Text(
              '当前版本',
              style: TextStyle(
                fontSize: AppTokens.fontGroupTitle,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (release.added.isNotEmpty)
            _group('新增', release.added, scheme.primary),
          if (release.fixed.isNotEmpty) ...[
            if (release.added.isNotEmpty) const SizedBox(height: 12),
            _group('修复', release.fixed, AppTokens.expenseColor),
          ],
        ],
      ),
    );
  }

  /// 分类小标题 + 要点列表（字号沿用设置域基准令牌）。
  Widget _group(String title, List<String> items, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: AppTokens.fontGroupTitle,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        const SizedBox(height: 6),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '· $item',
              style: const TextStyle(
                fontSize: AppTokens.fontTileSubtitle,
                height: 1.5,
                color: AppTokens.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}
