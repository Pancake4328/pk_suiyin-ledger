import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_providers.dart';
import '../accounts/assets_screen.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_providers.dart';
import '../goals/goals_providers.dart';
import '../journals/journals_providers.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/ledger_screen.dart';
import '../transactions/quick_entry_screen.dart';

/// 底部胶囊导航主壳：五页（账单/洞察/记账/资产/设置）。P2 账单实做；P3 记账实做。
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _index = 0;
  DateTime? _lastBackAt; // 双击退出计时
  bool _loadedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  /// 启动首载：登录进入主壳后加载全部数据（旧主页此职责由 HomeScreen._ensureLoaded 承担，
  /// 改版后改为 MainShell 统一触发）。仅执行一次。
  Future<void> _loadInitial() async {
    if (_loadedOnce) return;
    _loadedOnce = true;
    final j = ref.read(journalsControllerProvider.notifier);
    await j.load(); // 先定当前账本
    await ref.read(accountsControllerProvider.notifier).load();
    await ref.read(transactionsControllerProvider.notifier).load();
    await ref.read(budgetsControllerProvider.notifier).load();
    await ref.read(goalsControllerProvider.notifier).load();
    await ref.read(categoriesControllerProvider.notifier).load();
    await ref.read(tagsControllerProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    const pages = <Widget>[
      LedgerScreen(), // 账单
      ReportsScreen(), // 洞察（P4 并入预算/目标）
      QuickEntryScreen(), // 记账（P3 实做）
      AssetsScreen(), // 资产（P3 实做）
      SettingsScreen(), // 设置（P4 扩充分类/标签/退出）
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_index == 2) {
          return; // 记账 tab：返回由 QuickEntry 内层独占处理（逐级回退/首层双击退出），此处不参与防误触累积
        }
        if (_index == 0) {
          // 账单 tab：双击返回才退出（防误触）
          final now = DateTime.now();
          final last = _lastBackAt;
          if (last != null && now.difference(last).inMilliseconds < 2000) {
            SystemNavigator.pop();
          } else {
            _lastBackAt = now;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('再按一次返回退出应用'),
              duration: Duration(seconds: 2),
            ));
          }
        } else {
          setState(() => _index = 0); // 洞察/资产/设置 tab：返回切回账单
        }
      },
      child: Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.92),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black12,
                      blurRadius: 10,
                      offset: Offset(0, 2)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _navItem(0, Icons.receipt_long_outlined, '账单'),
                  _navItem(1, Icons.insights_outlined, '洞察'),
                  _navItem(2, Icons.add_circle_outline, '记账', highlight: true),
                  _navItem(3, Icons.account_balance_wallet_outlined, '资产'),
                  _navItem(4, Icons.settings_outlined, '设置'),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label,
      {bool highlight = false}) {
    final selected = _index == index;
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => setState(() => _index = index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              highlight && !selected ? Icons.add_circle : icon,
              size: 26,
              color: highlight && !selected
                  ? Theme.of(context).colorScheme.primary
                  : color,
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: color)),
          ],
        ),
      ),
    );
  }
}