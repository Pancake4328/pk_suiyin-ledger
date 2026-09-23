import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/category_descendants.dart';

void main() {
  // 分类树：1(饮食) → 2(奶茶) → 3(蜜雪冰城)；4(交通) 顶级；5(地铁) 父=4。
  final parentOf = <int, int?>{
    1: null,
    2: 1,
    3: 2,
    4: null,
    5: 4,
  };

  group('descendantCategoryIds（分类祖先包含后代）', () {
    test('顶级分类：含自身 + 子 + 孙', () {
      expect(descendantCategoryIds([1], parentOf), {1, 2, 3});
      expect(descendantCategoryIds([4], parentOf), {4, 5});
    });

    test('二级分类：含自身 + 其子级（不含父/兄弟）', () {
      expect(descendantCategoryIds([2], parentOf), {2, 3});
      expect(descendantCategoryIds([2], parentOf), isNot(contains(1)));
      expect(descendantCategoryIds([2], parentOf), isNot(contains(4)));
    });

    test('三级（叶子）分类：仅自身', () {
      expect(descendantCategoryIds([3], parentOf), {3});
    });

    test('多顶级分类（如 吃+住 共享预算）：取并集', () {
      expect(descendantCategoryIds([1, 4], parentOf), {1, 2, 3, 4, 5});
    });

    test('重复输入幂等', () {
      expect(descendantCategoryIds([1, 1, 2], parentOf), {1, 2, 3});
    });

    test('空输入 = 不过滤：返回空集合', () {
      expect(descendantCategoryIds(const [], parentOf), isEmpty);
    });

    test('未知 / 孤立分类：至少含自身，不抛异常', () {
      expect(descendantCategoryIds([99], parentOf), {99});
      // 父已删除（parentOf 无此父）时，其自身仍包含。
      expect(descendantCategoryIds([3], {3: 888}), {3});
    });

    test('成环数据不会死循环', () {
      // 1 → 2 → 1 成环
      expect(descendantCategoryIds([1], {1: 2, 2: 1}), {1, 2});
    });
  });
}
