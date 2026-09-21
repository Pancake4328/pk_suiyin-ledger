import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/shared/category_display.dart';

Category cat(int id, String name) => Category(
      id: id,
      journalId: 1,
      name: name,
      icon: 'x',
      sort: id,
      type: 'expense',
    );

void main() {
  final roots = <CategoryNode>[
    CategoryNode(cat(1, '饮食'), [
      CategoryNode(cat(2, '奶茶'), [
        CategoryNode(cat(3, '蜜雪冰城'), const []),
      ]),
      CategoryNode(cat(4, '正餐'), const []),
    ]),
    CategoryNode(cat(5, '交通'), const []),
  ];

  test('一级分类：路径名 = 自身名称', () {
    final m = buildCategoryPathNames(roots);
    expect(m[1], '饮食');
    expect(m[5], '交通');
  });

  test('二级分类：父-子', () {
    expect(buildCategoryPathNames(roots)[2], '饮食-奶茶');
  });

  test('三级分类：一级-二级-三级（用户举例）', () {
    expect(buildCategoryPathNames(roots)[3], '饮食-奶茶-蜜雪冰城');
  });

  test('分隔符可定制', () {
    expect(buildCategoryPathNames(roots, separator: ' / ')[3], '饮食 / 奶茶 / 蜜雪冰城');
  });

  test('空树 → 空映射；categoryPathNameOf 对 null/未知 id 返回 null', () {
    expect(buildCategoryPathNames(const []), isEmpty);
    final m = buildCategoryPathNames(roots);
    expect(categoryPathNameOf(m, null), isNull);
    expect(categoryPathNameOf(m, 999), isNull);
    expect(categoryPathNameOf(m, 3), '饮食-奶茶-蜜雪冰城');
  });
}
