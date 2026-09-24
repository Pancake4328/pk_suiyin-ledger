import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/category_seeds.dart';
import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/category_depth.dart';
import '../../shared/category_descendants.dart';
import '../journals/journals_providers.dart';

/// 分类树节点：顶级节点 children 非空表示存在子分类。
class CategoryNode {
  CategoryNode(this.category, this.children);

  final Category category;
  final List<CategoryNode> children;
}

class CategoriesController extends Notifier<List<CategoryNode>> {
  AppDatabase get _db => ref.read(databaseProvider);

  int? get _currentJournalId =>
      ref.read(journalsControllerProvider.notifier).currentJournalId;

  @override
  List<CategoryNode> build() => const [];

  /// 加载当前账本分类并构建两级树（顶级在前，按 parent 分组、sort 升序）。
  Future<void> load() async {
    final journalId = _currentJournalId;
    if (journalId == null) {
      state = const [];
      return;
    }
    final rows = await (_db.select(_db.categories)
          ..where((t) => t.journalId.equals(journalId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.sort),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    final nodes = <int, CategoryNode>{
      for (final row in rows) row.id: CategoryNode(row, []),
    };
    final roots = <CategoryNode>[];
    for (final row in rows) {
      final node = nodes[row.id]!;
      final parent = row.parentId == null ? null : nodes[row.parentId];
      if (parent == null) {
        roots.add(node);
      } else {
        parent.children.add(node);
      }
    }
    state = roots;
  }

  /// 首次使用时确保内置默认分类存在（由 seedDefaultCategories 幂等判断）。
  Future<void> ensureSeeded() async {
    final journalId = _currentJournalId;
    if (journalId == null) return;
    await seedDefaultCategories(_db, journalId);
    await load();
  }

  Future<Category> create({
    required int journalId,
    int? parentId,
    required String name,
    String icon = '🏷️',
    required String type,
    int? sort,
  }) async {
    if (type != 'expense' && type != 'income') {
      throw StateError('分类类型必填且只能为 expense/income');
    }
    final parent = parentId == null ? null : await _requireParent(parentId);
    if (parent != null && parent.type != type) {
      throw StateError('子分类类型必须与父分类一致');
    }
    final effectiveSort = sort ?? await _nextSort(journalId, parentId);
    final id = await _db.into(_db.categories).insert(CategoriesCompanion.insert(
          journalId: journalId,
          parentId: Value(parentId),
          name: name,
          icon: Value(icon),
          sort: Value(effectiveSort),
          type: type,
        ));
    await load();
    return (await (_db.select(_db.categories)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<Category> update(
    int id, {
    String? name,
    String? icon,
    String? type,
    int? parentId,
    int? sort,
  }) async {
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
    final newType = type ?? category.type;
    if (newType != 'expense' && newType != 'income') {
      throw StateError('分类类型必填且只能为 expense/income');
    }
    final newParentId = parentId ?? category.parentId;
    if (newParentId != null) {
      if (newParentId == id) {
        throw StateError('不能形成循环');
      }
      final parent = await _requireParent(newParentId);
      if (parent.type != newType) {
        throw StateError('子分类类型必须与父分类一致');
      }
      if (await _formsCycle(id, newParentId)) {
        throw StateError('不能形成循环');
      }
    }
    final effectiveSort = sort ?? category.sort;
    await (_db.update(_db.categories)..where((t) => t.id.equals(id)))
        .write(CategoriesCompanion(
      name: name == null ? const Value.absent() : Value(name),
      icon: icon == null ? const Value.absent() : Value(icon),
      type: type == null ? const Value.absent() : Value(type),
      parentId: parentId == null ? const Value.absent() : Value(parentId),
      sort: sort == null ? const Value.absent() : Value(sort),
    ));
    if (sort == null) {
      await (_db.update(_db.categories)..where((t) => t.id.equals(id)))
          .write(CategoriesCompanion(sort: Value(effectiveSort)));
    }
    await load();
    return (await (_db.select(_db.categories)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  /// 把分类 [id] 移动到父级 [newParentId]（`null` = 顶级分类）。
  ///
  /// 二十八期 F1：**只改父子关系**，分类本身与全部后代（子 / 孙 / …）id 不变、
  /// 流水数据不动。失败时抛 [StateError]（带用户可读文案），调用方用统一提示告知：
  /// - 父分类不存在 / 与自身**类型不一致**；
  /// - 目标是**自身或其后代** → 禁止成环；
  /// - 移动后**自身及全部后代**最大深度 > [maxCategoryDepth] → 禁止保存。
  ///
  /// 成功后同级排序按既有 `sort` 规则**落在同级末尾**（复用 [_nextSort]）。
  Future<void> moveToParent(int id, int? newParentId) async {
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
    if (newParentId != null) {
      final parent = await _requireParent(newParentId);
      if (parent.type != category.type) {
        throw StateError('子分类类型必须与父分类一致');
      }
      if (newParentId == id || await _formsCycle(id, newParentId)) {
        throw StateError('不能把分类移动到它自己或它的子分类下');
      }
    }
    final parentOf = await _parentMap();
    final idDepth = categoryDepthOf(id, parentOf);
    final newIdDepth =
        (newParentId == null ? 0 : categoryDepthOf(newParentId, parentOf)) + 1;
    // 子树高度（相对移动节点，含自身）：移动不改相对结构，故可直接平移。
    var subtreeHeight = 1;
    for (final descendantId in descendantCategoryIds([id], parentOf)) {
      final relative = categoryDepthOf(descendantId, parentOf) - idDepth + 1;
      if (relative > subtreeHeight) subtreeHeight = relative;
    }
    if (newIdDepth + subtreeHeight - 1 > maxCategoryDepth) {
      throw StateError('移动到该父级后会超过三级分类');
    }
    final newSort = await _nextSort(category.journalId, newParentId);
    await (_db.update(_db.categories)..where((t) => t.id.equals(id)))
        .write(CategoriesCompanion(
      parentId: Value(newParentId),
      sort: Value(newSort),
    ));
    await load();
  }

  /// 分类 [parentId] 下能否再新建子分类（按**实际深度**判断，含历史超限数据）。
  ///
  /// 复用 [category_depth] 的判定，供新建入口在选择父级后先行校验。
  Future<bool> canAddChildTo(int parentId) async {
    final parentOf = await _parentMap();
    return canCreateChildOf(parentId, parentOf);
  }

  /// 删除分类。
  ///
  /// 决策 D2=C：**分类下仍有子分类时禁止删除**（须先删除或移走子分类），
  /// 抛 [StateError] 由调用方提示用户。
  Future<void> delete(int id) async {
    final category = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (category == null) {
      throw StateError('分类不存在');
    }
    final childCount = await (_db.selectOnly(_db.categories)
          ..addColumns([_db.categories.id.count()])
          ..where(_db.categories.parentId.equals(id)))
        .map((row) => row.read(_db.categories.id.count()) ?? 0)
        .getSingle();
    if (childCount > 0) {
      throw StateError('该分类下还有 $childCount 个子分类，请先处理子分类');
    }
    await (_db.delete(_db.categories)..where((t) => t.id.equals(id))).go();
    await load();
  }

  /// 在同一父级内按新顺序重排子分类（拖拽排序后调用）：
  /// 把 [parentId] 下全部子分类的 sort 依 [orderedIds] 的顺序写成 0..n-1。
  Future<void> reorderSiblings(int? parentId, List<int> orderedIds) async {
    await _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.categories)
              ..where((t) => t.id.equals(orderedIds[i])))
            .write(CategoriesCompanion(sort: Value(i)));
      }
    });
    await load();
  }

  Future<Category> _requireParent(int parentId) async {
    final parent = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(parentId)))
        .getSingleOrNull();
    if (parent == null) {
      throw StateError('父分类不存在');
    }
    return parent;
  }

  /// 「分类 id → 父 id」全量映射（父为 null = 顶级），供深度 / 后代 / 成环判定。
  Future<Map<int, int?>> _parentMap() async {
    final rows = await _db.select(_db.categories).get();
    return {for (final row in rows) row.id: row.parentId};
  }

  /// 从 newParentId 沿父链向上遍历；若中途命中 selfId 则形成循环。
  Future<bool> _formsCycle(int selfId, int newParentId) async {
    final seen = <int>{};
    int? cursor = newParentId;
    while (cursor != null && seen.add(cursor)) {
      if (cursor == selfId) return true;
      final row = await (_db.select(_db.categories)
            ..where((t) => t.id.equals(cursor!)))
          .getSingleOrNull();
      cursor = row?.parentId;
    }
    return false;
  }

  /// 同层级（parentId 相同）现有最大 sort + 1。
  Future<int> _nextSort(int journalId, int? parentId) async {
    final query = _db.selectOnly(_db.categories)
      ..addColumns([_db.categories.sort.max()])
      ..where(_db.categories.journalId.equals(journalId));
    if (parentId == null) {
      query.where(_db.categories.parentId.isNull());
    } else {
      query.where(_db.categories.parentId.equals(parentId));
    }
    final max = await query.map((row) => row.read(_db.categories.sort.max()))
        .getSingle();
    return (max ?? -1) + 1;
  }
}

class TagsController extends Notifier<List<Tag>> {
  AppDatabase get _db => ref.read(databaseProvider);

  @override
  List<Tag> build() => const [];

  Future<void> load() async {
    final rows = await (_db.select(_db.tags)
          ..orderBy([(t) => OrderingTerm.asc(t.sort)]))
        .get();
    state = rows;
  }

  Future<Tag> create(String name, {String? color}) async {
    final nameTrim = name.trim();
    if (nameTrim.isEmpty) {
      throw StateError('标签名称不能为空');
    }
    final exists = await (_db.select(_db.tags)
          ..where((t) => t.name.equals(nameTrim)))
        .getSingleOrNull();
    if (exists != null) {
      throw StateError('标签已存在');
    }
    final maxSortRow = await (_db.selectOnly(_db.tags)
          ..addColumns([_db.tags.sort.max()]))
        .getSingle();
    final nextSort = (maxSortRow.read(_db.tags.sort.max()) ?? 0) + 1;
    final id = await _db.into(_db.tags).insert(TagsCompanion.insert(
          name: nameTrim,
          color: Value(color),
          sort: Value(nextSort),
        ));
    await load();
    return (await (_db.select(_db.tags)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<Tag> update(int id, {String? name, String? color}) async {
    final tag = await (_db.select(_db.tags)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (tag == null) {
      throw StateError('标签不存在');
    }
    final newName = (name ?? tag.name).trim();
    if (newName.isEmpty) {
      throw StateError('标签名称不能为空');
    }
    if (newName != tag.name) {
      final exists = await (_db.select(_db.tags)
            ..where((t) => t.name.equals(newName)))
          .getSingleOrNull();
      if (exists != null) {
        throw StateError('标签已存在');
      }
    }
    await (_db.update(_db.tags)..where((t) => t.id.equals(id)))
        .write(TagsCompanion(
      name: name == null ? const Value.absent() : Value(newName),
      color: color == null ? const Value.absent() : Value(color),
    ));
    await load();
    return (await (_db.select(_db.tags)..where((t) => t.id.equals(id)))
        .getSingle());
  }

  Future<void> delete(int id) async {
    final tag = await (_db.select(_db.tags)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (tag == null) {
      throw StateError('标签不存在');
    }
    await _db.transaction(() async {
      await (_db.delete(_db.txTags)..where((t) => t.tagId.equals(id))).go();
      await (_db.delete(_db.tags)..where((t) => t.id.equals(id))).go();
    });
    await load();
  }

  /// 按给定顺序重排全部标签（拖拽排序后调用）：写入 sort = 新下标。
  Future<void> reorder(List<int> orderedIds) async {
    await _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.tags)..where((t) => t.id.equals(orderedIds[i])))
            .write(TagsCompanion(sort: Value(i)));
      }
    });
    await load();
  }
}