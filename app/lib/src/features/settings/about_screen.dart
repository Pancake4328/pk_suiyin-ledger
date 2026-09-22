import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../shared/app_channel.dart';
import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import 'version_info_screen.dart';

/// 关于软件：应用信息、渠道、版本、仓库地址、开源致谢与隐私说明。
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  /// 项目仓库地址（自建 Gitea）
  static const String repoUrl =
      'http://192.168.5.175:8418/hermes/suiyin-ledger';

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String _version = '—';
  String _build = '—';
  String _packageName = '—';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version.isEmpty ? '—' : info.version;
        _build = info.buildNumber.isEmpty ? '—' : info.buildNumber;
        _packageName = info.packageName.isEmpty ? '—' : info.packageName;
      });
    } catch (_) {
      // 读取失败时保持占位符，不影响界面
    }
  }

  /// 打开「版本信息 / 更新日志」页。
  void _openVersionInfo() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VersionInfoScreen()),
    );
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label已复制'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final channelLabel = switch (AppChannel.name) {
      'alpha' => '内测版',
      'beta' => '公测版',
      _ => '正式版',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          4,
          AppTokens.gapPage,
          24,
        ),
        children: [
          // 品牌区
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
          child: Column(
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: Alignment.center,
                child: const AppIconView(
                  icon: AppIcons.fallbackAccount,
                  size: 42,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                AppChannel.appName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              // 版本号可点开查看版本信息 / 更新日志。
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _openVersionInfo,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '版本 $_version ($_build)',
                        style: const TextStyle(
                          fontSize: AppTokens.fontTileSubtitle,
                          color: AppTokens.textTertiary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: AppTokens.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // 应用信息
        SectionCard(
          title: '应用信息',
          child: Column(
            children: [
              SoftListTile(
                title: '应用名称',
                icon: Icons.badge_outlined,
                trailingText: AppChannel.appName,
                dense: true,
              ),
              SoftListTile(
                title: '发布渠道',
                icon: Icons.layers_outlined,
                trailingText: channelLabel,
                dense: true,
              ),
              SoftListTile(
                title: '版本号',
                icon: Icons.tag,
                trailingText: _version,
                showChevron: true,
                onTap: _openVersionInfo,
                dense: true,
              ),
              SoftListTile(
                title: '构建号',
                icon: Icons.build_outlined,
                trailingText: _build,
                dense: true,
              ),
              SoftListTile(
                title: '包名',
                icon: Icons.android,
                trailingText: _packageName,
                dense: true,
              ),
            ],
          ),
        ),

        // 项目仓库
        SectionCard(
          title: '项目仓库',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AboutScreen.repoUrl,
                style: const TextStyle(
                  fontSize: AppTokens.fontTileSubtitle,
                  color: AppTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _copy(AboutScreen.repoUrl, '仓库地址'),
                      icon: const Icon(Icons.link, size: 18),
                      label: const Text('复制地址'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 隐私说明
        const SectionCard(
          title: '数据与隐私',
          child: Text(
            '碎银本是一款离线优先的记账应用：账目数据只保存在你自己的设备上，'
            '无需注册、无需联网，也不会上传到任何服务器。'
            '删除应用会同时删除本地数据，请定期使用「备份与恢复」导出备份文件。',
            style: TextStyle(
              fontSize: AppTokens.fontTileSubtitle,
              height: 1.6,
              color: AppTokens.textSecondary,
            ),
          ),
        ),

        // 开源致谢
        const SectionCard(
          title: '开源致谢',
          child: Text(
            '本应用基于以下开源项目构建：\n'
            '· Flutter / Dart（BSD-3-Clause）\n'
            '· drift、sqlite3（MIT / Public Domain）\n'
            '· flutter_riverpod（MIT）\n'
            '· flutter_svg（MIT）\n'
            '· package_info_plus（BSD-3-Clause）\n'
            '· simple-icons 品牌图标（CC0-1.0，可免费商用）\n'
            '· 其余金融/银行卡图标为项目自绘。',
            style: TextStyle(
              fontSize: AppTokens.fontTileSubtitle,
              height: 1.7,
              color: AppTokens.textSecondary,
            ),
          ),
        ),

        const SizedBox(height: 8),
        const Center(
          child: Text(
            '© 2026 碎银本 · Suiyin Ledger',
            style: TextStyle(
                fontSize: AppTokens.fontTileSubtitle,
                color: AppTokens.textTertiary),
          ),
        ),
        ],
      ),
    );
  }
}
