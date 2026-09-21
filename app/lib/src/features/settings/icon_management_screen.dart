import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';

/// 账户类型 → 默认图标 key（与账户表单保持等价规则）。
const _defaultAccountIconByType = <String, String>{
  'cash': 'custom:cash',
  'savings': 'custom:card_savings',
  'credit': 'custom:card_credit',
  'wechat': 'brand:wechat',
  'alipay': 'brand:alipay',
  'other': 'custom:card_bank',
};

/// 图标管理页：统一修改当前账本分类与账户的图标。
///
/// 顶部「分类 / 账户」PillTabs 切换；分类栏列出全部（含子分类，按层级缩进），
/// 账户栏列出全部账户；点击行弹出共享图标选择器并即时保存。
/// AppBar 菜单支持将当前栏全部图标恢复为默认。
class IconManagementScreen extends ConsumerStatefulWidget {
  const IconManagementScreen({super.key});

  @override
  ConsumerState<IconManagementScreen> createState() =>
      _IconManagementScreenState();
}

class _IconManagementScreenState extends ConsumerState<IconManagementScreen> {
  int _tabIndex = 0;

  /// 分类默认图标（与分类管理页新建时一致）。
  String _defaultCategoryIcon() => AppIcons.fallbackCategory.key;

  /// 账户默认图标：先按名称匹配（微信 / 支付宝等），未命中再按类型推导。
  String _defaultAccountIcon(AccountBrief account) {
    final byName = defaultIconForName(account.name);
    if (byName != 'custom:card_bank') return byName;
    return _defaultAccountIconByType[account.type] ?? 'custom:card_bank';
  }

  Future<void> _pickCategoryIcon(CategoryNode node) async {
    final c = node.category;
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showIconPickerSheet(
      context: context,
      current: c.icon,
      title: '选择「${c.name}」的图标',
      fallback: AppIcons.fallbackCategory,
    );
    if (picked == null) return;
    final icon = picked.isEmpty ? _defaultCategoryIcon() : picked;
    if (icon == c.icon) return;
    await ref.read(categoriesControllerProvider.notifier).update(
          c.id,
          icon: icon,
        );
    messenger.showSnackBar(
      SnackBar(content: Text('已更新「${c.name}」的图标')),
    );
  }

  Future<void> _pickAccountIcon(AccountBrief account) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showIconPickerSheet(
      context: context,
      current: account.icon,
      title: '选择「${account.name}」的图标',
      fallback: AppIcons.fallbackAccount,
    );
    if (picked == null) return;
    final icon = picked.isEmpty ? _defaultAccountIcon(account) : picked;
    if (icon == account.icon) return;
    await ref.read(accountsControllerProvider.notifier).update(
          account.id,
          icon: icon,
        );
    messenger.showSnackBar(
      SnackBar(content: Text('已更新「${account.name}」的图标')),
    );
  }

  /// 将当前栏全部条目图标恢复为默认（相同则跳过写库）。
  Future<void> _restoreDefaults(int tabIndex) async {
    final isCategory = tabIndex == 0;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复默认图标'),
        content: Text(
          isCategory ? '将把全部分类图标恢复为默认，是否继续？' : '将把全部账户图标恢复为默认，是否继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;

    if (isCategory) {
      final notifier = ref.read(categoriesControllerProvider.notifier);
      final rows = _flatten(ref.read(categoriesControllerProvider));
      for (final row in rows) {
        final c = row.node.category;
        final def = _defaultCategoryIcon();
        if (c.icon == def) continue;
        await notifier.update(c.id, icon: def);
      }
    } else {
      final notifier = ref.read(accountsControllerProvider.notifier);
      final accounts = ref.read(accountsControllerProvider);
      for (final account in accounts) {
        final def = _defaultAccountIcon(account);
        if (account.icon == def) continue;
        await notifier.update(account.id, icon: def);
      }
    }

    if (!mounted) return;
    messenger.showSnackBar(const SnackBar(content: Text('已恢复默认图标')));
  }

  List<_CategoryRow> _flatten(List<CategoryNode> nodes) {
    final rows = <_CategoryRow>[];
    void walk(List<CategoryNode> level, int depth) {
      for (final node in level) {
        rows.add(_CategoryRow(node: node, depth: depth));
        if (node.children.isNotEmpty) walk(node.children, depth + 1);
      }
    }

    walk(nodes, 0);
    return rows;
  }

  Widget _buildCategoryTab() {
    final nodes = ref.watch(categoriesControllerProvider);
    final categoryPathNames = buildCategoryPathNames(nodes);
    final rows = _flatten(nodes);
    if (rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 48),
        child: EmptyState(icon: Icons.category_outlined, title: '暂无分类'),
      );
    }
    return SoftGroupCard(
      children: [
        for (final row in rows)
          SoftListTile(
            title: categoryPathNames[row.node.category.id] ??
                row.node.category.name,
            leading: StoredIcon(
              row.node.category.icon,
              size: 22,
              fallback: AppIcons.fallbackCategory,
            ),
            padding: EdgeInsets.only(
              left: 16 + 22.0 * (row.depth > 3 ? 3 : row.depth),
              right: 16,
              top: 11,
              bottom: 11,
            ),
            trailing: const Icon(
              Icons.chevron_right,
              size: 18,
              color: AppTokens.textTertiary,
            ),
            onTap: () => _pickCategoryIcon(row.node),
          ),
      ],
    );
  }

  Widget _buildAccountTab() {
    final accounts = ref.watch(accountsControllerProvider);
    if (accounts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 48),
        child: EmptyState(icon: Icons.account_balance_wallet_outlined, title: '暂无账户'),
      );
    }
    return SoftGroupCard(
      children: [
        for (final a in accounts)
          SoftListTile(
            title: a.name,
            leading: StoredIcon(
              a.icon,
              size: 22,
              fallback: AppIcons.fallbackAccount,
            ),
            trailing: const Icon(
              Icons.chevron_right,
              size: 18,
              color: AppTokens.textTertiary,
            ),
            onTap: () => _pickAccountIcon(a),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('图标管理'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '恢复默认图标',
            icon: const Icon(Icons.settings_backup_restore),
            onSelected: (value) => _restoreDefaults(value == 'category' ? 0 : 1),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'category',
                child: Text('恢复默认图标（分类）'),
              ),
              PopupMenuItem(
                value: 'account',
                child: Text('恢复默认图标（账户）'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gapPage,
              12,
              AppTokens.gapPage,
              4,
            ),
            child: PillTabs(
              items: const ['分类', '账户'],
              selectedIndex: _tabIndex,
              onChanged: (i) => setState(() => _tabIndex = i),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gapPage,
                12,
                AppTokens.gapPage,
                12,
              ),
              children: [
                _tabIndex == 0 ? _buildCategoryTab() : _buildAccountTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 扁平化后的一行：分类节点与缩进层级。
class _CategoryRow {
  const _CategoryRow({required this.node, required this.depth});

  final CategoryNode node;
  final int depth;
}
