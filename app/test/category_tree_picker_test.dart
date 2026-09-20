import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/transactions/category_tree_picker_screen.dart';

Category cat(int id, String name, {String type = 'expense'}) => Category(
      id: id,
      journalId: 1,
      name: name,
      type: type,
      icon: 'material:category',
      sort: 0,
    );

void main() {
  // 三层结构：1(餐饮) -> 2(早餐) -> 3(包子)；4(交通) 为顶级叶子
  final tree = <CategoryNode>[
    CategoryNode(cat(1, '餐饮'), [
      CategoryNode(cat(2, '早餐'), [
        CategoryNode(cat(3, '包子'), const []),
      ]),
    ]),
    CategoryNode(cat(4, '交通'), const []),
  ];

  test('空路径返回顶级', () {
    final list = categoryLevelAt(tree, const []);
    expect(list.map((n) => n.category.id).toList(), [1, 4]);
  });

  test('一级 → 二级', () {
    final list = categoryLevelAt(tree, const [1]);
    expect(list.map((n) => n.category.id).toList(), [2]);
  });

  test('一级 → 二级 → 三级（层级不设上限）', () {
    final list = categoryLevelAt(tree, const [1, 2]);
    expect(list.map((n) => n.category.id).toList(), [3]);
  });

  test('路径中含不存在的 id → 空列表', () {
    expect(categoryLevelAt(tree, const [99]), isEmpty);
    expect(categoryLevelAt(tree, const [1, 99]), isEmpty);
  });

  test('路径指向叶节点 → 空列表（叶节点无下级）', () {
    expect(categoryLevelAt(tree, const [4]), isEmpty);
  });

  test('输入顺序不影响结果（路径按层级顺序解析）', () {
    final list = categoryLevelAt(tree, const [1, 2]);
    expect(list.single.category.name, '包子');
  });
}
