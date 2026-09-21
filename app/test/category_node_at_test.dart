import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/category_tree_picker_screen.dart';

void main() {
  Category cat(int id, String name) => Category(
        id: id,
        journalId: 1,
        name: name,
        icon: 'x',
        sort: id,
        type: 'expense',
      );

  // 树：一级A(id=1) → 子A1(id=2) → 孙A1a(id=3)；一级B(id=4)
  final tree = <CategoryNode>[
    CategoryNode(cat(1, 'A'), [
      CategoryNode(cat(2, 'A1'), [
        CategoryNode(cat(3, 'A1a'), const []),
      ]),
    ]),
    CategoryNode(cat(4, 'B'), const []),
  ];

  test('空路径 → null（顶级层无「本级」行）', () {
    expect(categoryNodeAt(tree, const []), isNull);
  });

  test('一级路径 → 返回该一级节点', () {
    expect(categoryNodeAt(tree, const [1])?.category.name, 'A');
  });

  test('三级路径 → 返回最末端节点（子分类名可用于选中本级）', () {
    expect(categoryNodeAt(tree, const [1, 2, 3])?.category.name, 'A1a');
  });

  test('路径含不存在的 id → null（防御脏数据）', () {
    expect(categoryNodeAt(tree, const [1, 99]), isNull);
  });
}
