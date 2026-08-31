import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_management_screen.dart';
import '../home/home_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';

/// 底部胶囊导航主壳：五页（账单/洞察/记账/资产/设置）。
/// P1 临时接入：账单=HomeScreen、洞察=ReportsScreen、资产=AccountsManagementScreen、设置=SettingsScreen；记账=占位页（P3 实做）。
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    const pages = <Widget>[
      HomeScreen(), // 账单（P1 临时；P2 换 LedgerScreen）
      ReportsScreen(), // 洞察（P4 并入预算/目标）
      _PlaceholderPage(icon: Icons.add_circle_outline, title: '记账页（P3 实做）'),
      AccountsManagementScreen(), // 资产（P3 换 AssetsScreen）
      SettingsScreen(), // 设置（P4 扩充分类/标签/退出）
    ];
    return Scaffold(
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

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}