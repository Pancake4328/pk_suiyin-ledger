import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../shared/app_theme.dart';
import '../../shared/data_revision.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../../data/database_provider.dart';
import '../accounts/card_face_maintenance.dart';
import '../auth/auth_providers.dart';
import '../categories/categories_management_screen.dart';
import '../tags/tags_management_screen.dart';
import 'recurrence_management_screen.dart';
import 'stats_screen.dart';
import 'balance_check_screen.dart';
import 'icon_management_screen.dart';
import 'wipe_service.dart';
import '../budgets/budgets_management_screen.dart';
import 'backup_page.dart';
import 'about_screen.dart';
import 'theme_providers.dart';

/// 设置页：自动备份开关 + 一键清除。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _avatarEmoji = '🧑';

  @override
  void initState() {
    super.initState();
    _loadAvatar();
  }

  Future<void> _loadAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final a = prefs.getString('avatar_emoji');
    if (a != null && mounted) setState(() => _avatarEmoji = a);
  }

  Future<void> _editAccount() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final input = TextEditingController(text: _avatarEmoji);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑账户信息'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: input,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '头像（Emoji，如 🧑 🐱 🐶）',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            const Text('用户名在注册时设定，暂不支持修改',
                style: TextStyle(
                    fontSize: AppTokens.fontTileSubtitle, color: Colors.grey)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(input.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    input.dispose();
    if (saved == null || saved.isEmpty || !mounted) return;
    await prefs.setString('avatar_emoji', saved);
    if (mounted) setState(() => _avatarEmoji = saved);
  }

  /// 主题配色：8 个圆形色点，选中描边 + 对勾，点击实时生效。
  Widget _themePicker() {
    final current = ref.watch(themeSeedProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '主题配色',
            style: TextStyle(
              fontSize: AppTokens.fontTileTitle,
              fontWeight: FontWeight.w500,
              color: AppTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            '内置 8 套配色，选择即生效',
            style: TextStyle(
                fontSize: AppTokens.fontTileSubtitle,
                color: AppTokens.textTertiary),
          ),
          const SizedBox(height: 14),
          Column(
            children: [
              for (var row = 0; row < 2; row++) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = row * 4;
                        i < row * 4 + 4 && i < kThemePresets.length;
                        i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => ref
                            .read(themeSeedProvider.notifier)
                            .select(kThemePresets[i].key),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: kThemePresets[i].color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: current == kThemePresets[i].key
                                  ? AppTokens.textPrimary
                                  : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: current == kThemePresets[i].key
                              ? const Icon(Icons.check,
                                  size: 18, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
                if (row == 0) const SizedBox(height: 14),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.read(databaseProvider);
    final username =
        ref.watch(authControllerProvider).user?.username ?? '未登录';
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.gapPage,
          12,
          AppTokens.gapPage,
          12 + AppTokens.navFloatingInset,
        ),
        children: [
          // 账户
          SoftGroupCard(
            title: '账户',
            children: [
              SoftListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      Theme.of(context).colorScheme.primaryContainer,
                  child: Text(_avatarEmoji,
                      style: const TextStyle(fontSize: 20)),
                ),
                title: username,
                subtitle: '账户信息',
                trailing: const Icon(Icons.edit_outlined, size: 20),
                onTap: _editAccount,
              ),
            ],
          ),
          // 数据
          SoftGroupCard(
            title: '数据',
            children: [
              SoftListTile(
                title: '统计信息',
                subtitle: '流水总数、按时间与分类汇总、账户与收支合计',
                icon: Icons.insights_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const StatsScreen()),
                ),
              ),
              SoftListTile(
                title: '预算管理',
                subtitle: '按 日 / 周 / 月 / 季 / 年 查看与管理预算（切换账本后随之切换）',
                icon: Icons.savings_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const BudgetsManagementScreen()),
                ),
              ),
              SoftListTile(
                title: '分类管理',
                subtitle: '统一管理全部收支分类',
                icon: Icons.category_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('分类管理')),
                      body: const CategoriesManagementScreen(),
                    ),
                  ),
                ),
              ),
              SoftListTile(
                title: '标签管理',
                subtitle: '统一管理全部流水标签',
                icon: Icons.label_outline,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('标签管理')),
                      body: const TagsManagementScreen(),
                    ),
                  ),
                ),
              ),
              SoftListTile(
                title: '图标管理',
                subtitle: '统一管理分类与账户的图标',
                icon: Icons.palette_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const IconManagementScreen(),
                  ),
                ),
              ),
              SoftListTile(
                title: '周期规则',
                subtitle: '查看与管理自动生成规则及其生成记录',
                icon: Icons.repeat,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RecurrenceManagementScreen(),
                  ),
                ),
              ),
              SoftListTile(
                title: '余额体检',
                subtitle: '校验逐笔余额与账户余额是否一致，可一键修复',
                icon: Icons.fact_check_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const BalanceCheckScreen(),
                  ),
                ),
              ),
              SoftListTile(
                title: '压缩卡面图片',
                subtitle: '把已有账户卡面重新压成 JPEG，释放空间（可选，重复执行无副作用）',
                icon: Icons.compress,
                showChevron: true,
                onTap: () async {
                  final result = await CardFaceMaintenance(db).recompressAll();
                  if (!context.mounted) return;
                  if (!result.changed) {
                    showAppToast(context, '没有需要压缩的卡面');
                    return;
                  }
                  final kb = (result.savedBytes / 1024).round();
                  showAppToast(
                    context,
                    '已压缩 ${result.recompressed} 张卡面，释放约 $kb KB',
                  );
                },
              ),
              SoftListTile(
                title: '备份与恢复',
                subtitle: '自动备份 / 立即备份 / 导出到文件 / 打开备份文件夹 / 从文件恢复',
                icon: Icons.backup_outlined,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const BackupPage()),
                ),
              ),
              SoftListTile(
                title: '一键清除所有数据',
                subtitle: '删除全部账本/账户/流水/附件并重置',
                icon: Icons.delete_forever,
                iconColor: Colors.red,
                onTap: () async {
                  final nav = Navigator.of(context);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('一键清除'),
                      content:
                          const Text('将删除全部数据（含附件文件），且无法恢复。确定继续？'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('取消')),
                        FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('清除')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await WipeService(db).wipeAll();
                    // 四十期 F2：清库后广播（页面/缓存全部失效）
                    ref.read(dataRevisionProvider.notifier).bump();
                    ref.read(authControllerProvider.notifier).logout();
                    nav.pop();
                    if (context.mounted) { showAppToast(context, '已清除全部数据'); }
                  }
                },
              ),
            ],
          ),
          // 外观
          SoftGroupCard(
            title: '外观',
            children: [
              _themePicker(),
            ],
          ),
          SoftGroupCard(
            title: '关于',
            children: [
              SoftListTile(
                title: '关于软件',
                subtitle: '版本、渠道、开源致谢与隐私说明',
                icon: Icons.info_outline,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
                ),
              ),
            ],
          ),
          SoftGroupCard(
            children: [
              SoftListTile(
                title: '退出登录',
                icon: Icons.logout,
                iconColor: Colors.red,
                onTap: () async {
                  final nav = Navigator.of(context);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('退出登录'),
                      content: const Text('确定退出当前账号？'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('取消')),
                        FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('退出')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    nav.popUntil((r) => r.isFirst);
                    ref.read(authControllerProvider.notifier).logout();
                    if (context.mounted) { showAppToast(context, '已退出登录'); }
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
