import 'package:flutter/material.dart';

import '../tags/tags_management_screen.dart';
import 'categories_management_screen.dart';

/// 分类/标签管理入口页（TabBar 两页签）。
class ManagementTabsScreen extends StatelessWidget {
  const ManagementTabsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('分类与标签'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '分类'),
              Tab(text: '标签'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            CategoriesManagementScreen(),
            TagsManagementScreen(),
          ],
        ),
      ),
    );
  }
}