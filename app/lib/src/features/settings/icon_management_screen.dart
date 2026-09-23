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
/// 顶部「分类 / 账户」PillTabs 切换；分类栏内再用「支出 / 收入」PillTabs
/// 过滤当前类型的分类树（二十五期 F4），账户栏保持平铺列表。
/// 点击行弹出共享图标选择器并即时保存；AppBar 菜单支持将当前栏全部图标恢复为默认。
class IconManagementScreen extends ConsumerStatefulWidget {
  const IconManagementScreen({super.key});

  @override
  ConsumerState<IconManagementScreen> createState() =>
      _IconManagementScreenState();
}

class _IconManagementScreenState extends ConsumerState<IconManagementScreen> {
  int _tabIndex = 0;

  /// 分类栏的收支类型：0=支出、1=收入（二十五期 F4）。
  int _typeIndex = 0;

  /// 已展开的分类节点 id（默认全部折叠：只显示一级分类）。
  final Set<int> _expandedIds = <int>{};

  String get _type => _typeIndex == 0 ? 'expense' : 'income';

  String get _typeLabel => _typeIndex == 0 ? '支出' : '收入';

  /// 仅保留当前收支类型的分类树（子分类类型与父一致，递归过滤更稳健）。
  List<CategoryNode> _filterByType(List<CategoryNode> nodes) => [
        for (final node in nodes)
          if (node.category.type == _type)
            CategoryNode(node.category, _filterByType(node.children)),
      ];

  void _toggle(int categoryId) {
    setState(() {
      if (!_expandedIds.remove(categoryId)) {
        _expandedIds.add(categoryId);
      }
    });
  }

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

  /// 将当前栏条目图标恢复为默认（相同则跳过写库）。
  ///
  /// 分类栏（二十五期 F4）：作用范围 = **当前显示的收支类型**（仅支出或仅收入），
  /// 不含另一类型；账户栏仍作用于全部账户。
  Future<void> _restoreDefaults(int tabIndex) async {
    final isCategory = tabIndex == 0;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复默认图标'),
        content: Text(
          isCategory
              ? '将把全部$_typeLabel分类图标恢复为默认，是否继续？'
              : '将把全部账户图标恢复为默认，是否继续？',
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
      // 仅当前类型（支出/收入）的分类，避免误改另一类型。
      final rows =
          _flatten(_filterByType(ref.read(categoriesControllerProvider)));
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

  /// 全量平铺（含全部层级，供「恢复默认图标」遍历用；不受折叠影响）。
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

  /// 当前可见行：一级分类始终显示；子级仅在其父节点展开时出现。
  List<_CategoryRow> _visibleRows(List<CategoryNode> nodes) {
    final rows = <_CategoryRow>[];
    void walk(List<CategoryNode> level, int depth) {
      for (final node in level) {
        rows.add(_CategoryRow(node: node, depth: depth));
        if (node.children.isNotEmpty &&
            _expandedIds.contains(node.category.id)) {
          walk(node.children, depth + 1);
        }
      }
    }

    walk(nodes, 0);
    return rows;
  }

  Widget _buildCategoryTab() {
    // 二十五期 F4：分类栏按当前收支类型过滤，只显示该类型分类树。
    final nodes = _filterByType(ref.watch(categoriesControllerProvider));
    final categoryPathNames = buildCategoryPathNames(nodes);
    final rows = _visibleRows(nodes);
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 48),
        child: EmptyState(
          icon: Icons.category_outlined,
          title: '暂无$_typeLabel分类',
        ),
      );
    }
    return SoftGroupCard(
      children: [
        for (final row in rows)
          _buildCategoryRow(row, categoryPathNames),
      ],
    );
  }

  Widget _buildCategoryRow(
    _CategoryRow row,
    Map<int, String> categoryPathNames,
  ) {
    final node = row.node;
    final c = node.category;
    final hasChildren = node.children.isNotEmpty;
    final expanded = _expandedIds.contains(c.id);
    return SoftListTile(
      title: categoryPathNames[c.id] ?? c.name,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20,
            child: hasChildren
                ? IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    tooltip: expanded ? '折叠子分类' : '展开子分类',
                    icon: Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 16,
                    ),
                    onPressed: () => _toggle(c.id),
                  )
                : null,
          ),
          StoredIcon(
            c.icon,
            size: 22,
            fallback: AppIcons.fallbackCategory,
          ),
        ],
      ),
      padding: EdgeInsets.only(
        left: 16 + 22.0 * (row.depth > 3 ? 3 : row.depth),
        right: 16,
        top: 11,
        bottom: 11,
      ),
      // 与分类管理一致：有子级行「点整行」切换展开/折叠；叶子行点击即改图标。
      onTap: hasChildren
          ? () => _toggle(c.id)
          : () => _pickCategoryIcon(node),
      // 右侧统一为「调色板」按钮（有子级 / 叶子分类行都有），点它即改图标。
      trailing: _paletteButton(() => _pickCategoryIcon(node)),
    );
  }

  /// 行右侧统一的「调色板」按钮：点击进入共享图标选择器改图标。
  ///
  /// 二十六期 F4：分类行（含叶子）与账户行**所有行**都用它，
  /// 不再用箭头表示「可进入」，避免有的行有图标、有的没有。
  Widget _paletteButton(VoidCallback onPressed) => IconButton(
        tooltip: '更改图标',
        iconSize: 18,
        icon: const Icon(Icons.palette_outlined),
        onPressed: onPressed,
      );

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
            // 二十六期 F4：账户行右侧也用「调色板」改图标（原为箭头，非点击）。
            // 账户行不提供展开箭头（仅分类且有子级才有，位于行首）。
            trailing: _paletteButton(() => _pickAccountIcon(a)),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PillTabs(
                  items: const ['分类', '账户'],
                  selectedIndex: _tabIndex,
                  // 切换标签时重置分类展开状态（明确定义：回来即默认全折叠）。
                  onChanged: (i) => setState(() {
                    _tabIndex = i;
                    _expandedIds.clear();
                  }),
                ),
                // 二十五期 F4：分类栏内「支出 / 收入」切换，只服务图标管理。
                if (_tabIndex == 0) ...[
                  const SizedBox(height: 8),
                  PillTabs(
                    items: const ['支出', '收入'],
                    selectedIndex: _typeIndex,
                    // 切换类型时重置展开状态（与切标签一致：回到默认全折叠）。
                    onChanged: (i) => setState(() {
                      _typeIndex = i;
                      _expandedIds.clear();
                    }),
                  ),
                ],
              ],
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
