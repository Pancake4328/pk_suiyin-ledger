import 'package:drift/drift.dart';

import 'database.dart';

/// 内置默认支出分类（顶级）
const List<String> defaultExpenseCategories = ['餐饮', '交通', '居住', '购物', '娱乐', '医疗'];

/// 内置默认收入分类（顶级）
const List<String> defaultIncomeCategories = ['工资', '理财', '其他收入'];

/// 仅当该账本无任何分类时，插入默认分类（支出 6 类 + 收入 3 类）。
/// expense 组 type='expense'，income 组 type='income'，均为顶级分类、按序 sort。
Future<void> seedDefaultCategories(AppDatabase db, int journalId) async {
  final count = await (db.selectOnly(db.categories)
        ..addColumns([db.categories.id.count()])
        ..where(db.categories.journalId.equals(journalId)))
      .map((row) => row.read(db.categories.id.count())!)
      .getSingle();
  if (count > 0) return;

  await db.transaction(() async {
    for (var i = 0; i < defaultExpenseCategories.length; i++) {
      await db.into(db.categories).insert(CategoriesCompanion.insert(
            journalId: journalId,
            name: defaultExpenseCategories[i],
            icon: const Value('🏷️'),
            sort: Value(i),
            type: const Value('expense'),
          ));
    }
    for (var i = 0; i < defaultIncomeCategories.length; i++) {
      await db.into(db.categories).insert(CategoriesCompanion.insert(
            journalId: journalId,
            name: defaultIncomeCategories[i],
            icon: const Value('🏷️'),
            sort: Value(i),
            type: const Value('income'),
          ));
    }
  });
}