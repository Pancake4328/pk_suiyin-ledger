import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/category_display.dart';
import '../../shared/ui/category_picker_grid.dart';
import '../../shared/ui/empty_state.dart';
import 'categories_providers.dart';

/// 父级选择结果：`parentId == null` 表示「无（顶级分类）」。
///
/// 用包装类而非裸 `int?`，以便与「取消选择」（`Navigator.pop()` 无返回值）区分。
class ParentSelection {
  const ParentSelection(this.parentId);

  final int? parentId;
}

/// 分类父级选择次页（二十八期 F1，编辑/新建分类用）：
/// 与记账选分类一致的**平铺全层级**选择（复用 [CategoryPickerGrid] 与
/// [flattenCategoryTree]，显示 `饮食-奶茶` 完整路径、父子相邻）。
///
/// - **只列 [type] 类型**的分类（支出 / 收入）；
/// - 首格固定为「**无（顶级分类）**」；
/// - 选中后 `Navigator.pop(context, ParentSelection(...))` 返回。
class CategoryParentPickerScreen extends ConsumerWidget {
  const CategoryParentPickerScreen({
    super.key,
    required this.type,
    this.selectedId,
  });

  /// `expense` 或 `income`。
  final String type;
  final int? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roots = ref
        .watch(categoriesControllerProvider)
        .where((n) => n.category.type == type)
        .toList();
    final flat = flattenCategoryTree(roots);
    return Scaffold(
      appBar: AppBar(title: const Text('选择父级分类')),
      body: flat.isEmpty
          ? const Padding(
              padding: EdgeInsets.only(top: 48),
              child: EmptyState(
                icon: Icons.category_outlined,
                title: '该类型暂无其他分类',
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
                onPick: (item) => Navigator.of(context)
                    .pop(ParentSelection(item.node.category.id)),
                leadingTileBuilder: (tileWidth) => SizedBox(
                  width: tileWidth,
                  child: CategoryGridTile(
                    label: '无（顶级分类）',
                    icon: Icons.vertical_align_top,
                    selected: selectedId == null,
                    onTap: () => Navigator.of(context)
                        .pop(const ParentSelection(null)),
                  ),
                ),
              ),
            ),
    );
  }
}
