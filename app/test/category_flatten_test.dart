import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/shared/category_display.dart';

/// 二十四期 F4-1：DFS 平铺（父紧跟其后、同级保序）+ 路径名复用。
void main() {
  Category cat(int id, String name) => Category(
        id: id,
        journalId: 1,
        name: name,
        icon: 'x',
        sort: id,
        type: 'expense',
      );

  // 1 饮食 → [2 奶茶 → 3 蜜雪冰城, 4 正餐]；5 交通（一级叶子）
  final roots = <CategoryNode>[
    CategoryNode(cat(1, '饮食'), [
      CategoryNode(cat(2, '奶茶'), [
        CategoryNode(cat(3, '蜜雪冰城'), const []),
      ]),
      CategoryNode(cat(4, '正餐'), const []),
    ]),
    CategoryNode(cat(5, '交通'), const []),
  ];

  test('DFS 顺序：父紧跟其后（1→2→3→4→5），同级不打乱', () {
    final flat = flattenCategoryTree(roots);
    expect(flat.map((e) => e.node.category.id).toList(), [1, 2, 3, 4, 5]);
  });

  test('路径名复用 buildCategoryPathNames（一/二/三级）', () {
    final flat = flattenCategoryTree(roots);
    String pathOf(int id) =>
        flat.firstWhere((e) => e.node.category.id == id).pathName;
    expect(pathOf(1), '饮食');
    expect(pathOf(2), '饮食-奶茶');
    expect(pathOf(3), '饮食-奶茶-蜜雪冰城');
    expect(pathOf(4), '饮食-正餐');
    expect(pathOf(5), '交通');

    // 与直接调用 buildCategoryPathNames 完全一致。
    final names = buildCategoryPathNames(roots);
    for (final item in flat) {
      expect(item.pathName, names[item.node.category.id]);
    }
  });

  test('层级正确：饮食=1 / 奶茶=2 / 蜜雪冰城=3 / 正餐=2 / 交通=1', () {
    final flat = flattenCategoryTree(roots);
    Map<int, int> depths = {
      for (final e in flat) e.node.category.id: e.depth,
    };
    expect(depths, {1: 1, 2: 2, 3: 3, 4: 2, 5: 1});
  });

  test('分隔符可定制（透传给 buildCategoryPathNames）', () {
    final flat = flattenCategoryTree(roots, separator: ' / ');
    final id3 = flat.firstWhere((e) => e.node.category.id == 3);
    expect(id3.pathName, '饮食 / 奶茶 / 蜜雪冰城');
  });

  test('空树 → 空列表', () {
    expect(flattenCategoryTree(const []), isEmpty);
  });
}
