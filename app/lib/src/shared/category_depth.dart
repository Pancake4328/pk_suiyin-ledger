/// 分类层级深度工具（二十四期 I2：最多三级分类）。
///
/// 全站判断「能否在某分类下再建子分类」统一从这里取，避免各创建入口
/// 各写一份导致口径不一致。历史里已存在的深层分类（> 3 级）**不迁移、不删除**，
/// 只是不能再往下新建。
library;

/// 允许的最大分类层级：一级 / 二级 / 三级。
const int maxCategoryDepth = 3;

/// 超过层级上限时的统一提示文案。
const String maxCategoryDepthMessage = '最多支持三级分类';

/// 由「分类 id → 父 id」映射计算 [categoryId] 的深度（一级 = 1）。
///
/// 沿父链上溯；父链缺失（孤儿）或成环时，返回沿链**可达**的层数（至少 1），
/// 不抛异常、不死循环。
int categoryDepthOf(int categoryId, Map<int, int?> parentOf) {
  var depth = 1;
  final seen = <int>{categoryId};
  var current = parentOf[categoryId];
  while (current != null && seen.add(current)) {
    depth++;
    current = parentOf[current];
  }
  return depth;
}

/// 父分类深度为 [parentDepth]（一级 = 1）时，能否在其下新建子分类。
///
/// 规则：`parentDepth < [maxCategoryDepth]`（即第 3 级下不可再建）。
bool canCreateChildAtDepth(int parentDepth) => parentDepth < maxCategoryDepth;

/// 分类 [categoryId] 下能否再建子分类（先算深度再判断）。
bool canCreateChildOf(int categoryId, Map<int, int?> parentOf) =>
    canCreateChildAtDepth(categoryDepthOf(categoryId, parentOf));
