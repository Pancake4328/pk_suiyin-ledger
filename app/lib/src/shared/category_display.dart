/// 分类展示相关工具（二十三期 F1）。
///
/// 全站需要"完整分类名"的地方（账单页标题、流水详情、分类流水页、管理等）
/// 统一从这里取，避免各处各写一份导致口径不一致。
library;

import '../features/categories/categories_controller.dart' show CategoryNode;

/// 构建「分类 id → 完整路径名」映射。
///
/// 例：一级「饮食」→ 二级「奶茶」→ 三级「蜜雪冰城」
/// 得到：`{饮食.id: '饮食', 奶茶.id: '饮食-奶茶', 蜜雪冰城.id: '饮食-奶茶-蜜雪冰城'}`
///
/// [separator] 为层级分隔符，默认 `-`（用户指定）。
Map<int, String> buildCategoryPathNames(
  List<CategoryNode> roots, {
  String separator = '-',
}) {
  final result = <int, String>{};
  void walk(List<CategoryNode> nodes, String prefix) {
    for (final node in nodes) {
      final name = prefix.isEmpty
          ? node.category.name
          : '$prefix$separator${node.category.name}';
      result[node.category.id] = name;
      if (node.children.isNotEmpty) {
        walk(node.children, name);
      }
    }
  }

  walk(roots, '');
  return result;
}

/// 取单个分类的完整路径名（找不到时返回 `null`）。
String? categoryPathNameOf(
  Map<int, String> pathNames,
  int? categoryId,
) {
  if (categoryId == null) return null;
  final name = pathNames[categoryId];
  return (name == null || name.trim().isEmpty) ? null : name;
}
