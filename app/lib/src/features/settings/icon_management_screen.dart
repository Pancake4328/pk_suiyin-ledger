import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/icons/icon_picker.dart';
import '../../shared/ui/empty_state.dart';
import '../../shared/ui/section_card.dart';
import '../../shared/ui/soft_list_tile.dart';
import '../accounts/accounts_providers.dart';
import '../categories/categories_controller.dart';
import '../categories/categories_providers.dart';

/// 图标管理页：统一修改当前账本分类与账户的图标。
///
/// 顶部「分类 / 账户」PillTabs 切换；分类栏列出全部（含子分类，按层级缩进），
/// 点击行弹出共享图标选择器并即时保存；账户栏本轮仅渲染列表与图标。
class IconManagementScreen extends ConsumerStatefulWidget {
  const IconManagementScreen({super.key});

  @override
  ConsumerState<IconManagementScreen> createState() =>
      _IconManagementScreenState();
}

class _IconManagementScreenState extends ConsumerState<IconManagementScreen> {
  int _tabIndex = 0;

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
    await ref.read(categoriesControllerProvider.notifier).update(
          c.id,
          icon: picked,
        );
    messenger.showSnackBar(
      SnackBar(content: Text('已更新「${c.name}」的图标')),
    );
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
            title: row.node.category.name,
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
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('图标管理')),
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
