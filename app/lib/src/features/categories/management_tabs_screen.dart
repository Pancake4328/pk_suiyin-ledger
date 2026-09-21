import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../tags/tags_management_screen.dart';
import 'categories_management_screen.dart';

/// 分类/标签管理入口页（PillTabs 两页签）。
class ManagementTabsScreen extends StatefulWidget {
  const ManagementTabsScreen({super.key});

  @override
  State<ManagementTabsScreen> createState() => _ManagementTabsScreenState();
}

class _ManagementTabsScreenState extends State<ManagementTabsScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('分类与标签')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gapPage,
              8,
              AppTokens.gapPage,
              4,
            ),
            child: PillTabs(
              items: const ['分类', '标签'],
              selectedIndex: _index,
              onChanged: (i) => setState(() => _index = i),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: const [
                CategoriesManagementScreen(),
                TagsManagementScreen(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
