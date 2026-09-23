import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/ui/category_picker_grid.dart';
import '../../shared/ui/empty_state.dart';
import '../categories/categories_providers.dart';

/// 分类选择次页（二十五期 F5，编辑流水用）：
/// 类似记一笔的选分类——一次性平铺、三列等分网格、完整路径名、DFS 顺序
/// （复用 [CategoryPickerGrid] 与 [flattenCategoryTree]，无平行实现）。
///
/// **只显示 [type] 类型的分类**（支出 / 收入），标题标明当前类型；
/// 选中后 `Navigator.pop(context, categoryId)` 返回。
class TxCategoryPickerScreen extends ConsumerWidget {
  const TxCategoryPickerScreen({
    super.key,
    required this.type,
    this.selectedId,
  });

  /// 固定为流水类型：`expense` 或 `income`。
  final String type;
  final int? selectedId;

  static String titleFor(String type) =>
      type == 'income' ? '选择收入分类' : '选择支出分类';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roots = ref
        .watch(categoriesControllerProvider)
        .where((n) => n.category.type == type)
        .toList();
    final flat = flattenCategoryTree(roots);
    return Scaffold(
      appBar: AppBar(title: Text(titleFor(type))),
      body: flat.isEmpty
          ? const Padding(
              padding: EdgeInsets.only(top: 48),
              child: EmptyState(
                icon: Icons.category_outlined,
                title: '该类型暂无分类',
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gapPage,
                16,
                AppTokens.gapPage,
                16 + AppTokens.navFloatingInset,
              ),
              child: CategoryPickerGrid(
                items: flat,
                selectedId: selectedId,
                onPick: (item) =>
                    Navigator.of(context).pop(item.node.category.id),
              ),
            ),
    );
  }
}
