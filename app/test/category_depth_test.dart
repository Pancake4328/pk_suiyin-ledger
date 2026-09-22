import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/category_depth.dart';

/// 二十四期 F2-1：分类深度工具（一级 = 1；深度 < 3 才能建子分类）。
void main() {
  // 1 一级 → 2 二级 → 3 三级 → 4 四级（历史超限数据）
  const parentOf = <int, int?>{1: null, 2: 1, 3: 2, 4: 3};

  group('categoryDepthOf（一级 = 1）', () {
    test('一级 / 二级 / 三级 / 四级深度依次为 1 / 2 / 3 / 4', () {
      expect(categoryDepthOf(1, parentOf), 1);
      expect(categoryDepthOf(2, parentOf), 2);
      expect(categoryDepthOf(3, parentOf), 3);
      expect(categoryDepthOf(4, parentOf), 4);
    });

    test('孤儿（父 id 缺失）返回沿链可达层数，不抛异常', () {
      expect(categoryDepthOf(5, const {5: 99}), 2);
    });

    test('成环不死循环，返回可达层数', () {
      expect(categoryDepthOf(1, const {1: 2, 2: 1}), 2);
    });
  });

  group('canCreateChildAtDepth（< 3 才能建）', () {
    test('第 1 / 2 级允许新建子分类', () {
      expect(canCreateChildAtDepth(1), isTrue);
      expect(canCreateChildAtDepth(2), isTrue);
    });

    test('第 3 级及更深不允许新建子分类', () {
      expect(canCreateChildAtDepth(3), isFalse);
      expect(canCreateChildAtDepth(4), isFalse);
    });

    test('顶级（父深度 0）允许新建一级分类', () {
      expect(canCreateChildAtDepth(0), isTrue);
    });
  });

  group('canCreateChildOf（按分类 id 判断）', () {
    test('一级 / 二级可建，三级不可建', () {
      expect(canCreateChildOf(1, parentOf), isTrue);
      expect(canCreateChildOf(2, parentOf), isTrue);
      expect(canCreateChildOf(3, parentOf), isFalse);
      expect(canCreateChildOf(4, parentOf), isFalse);
    });
  });

  test('maxCategoryDepth == 3', () {
    expect(maxCategoryDepth, 3);
  });
}
