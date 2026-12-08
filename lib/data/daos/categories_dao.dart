import 'package:drift/drift.dart';

import '../database.dart';

part 'categories_dao.g.dart';

@DriftAccessor(tables: [Categories, Subcategories, Transactions, Budgets])
class CategoriesDao extends DatabaseAccessor<AppDatabase>
    with _$CategoriesDaoMixin {
  CategoriesDao(super.attachedDatabase);

  Stream<List<Category>> watchByType(
    CategoryType type, {
    bool includeHidden = false,
  }) {
    final query = select(categories)
      ..where((c) => c.type.equalsValue(type))
      ..orderBy([
        (c) => OrderingTerm(expression: c.sortOrder),
        (c) => OrderingTerm(expression: c.id), // 排序值相同時依建立順序
      ]);
    if (!includeHidden) {
      query.where((c) => c.isHidden.equals(false));
    }
    return query.watch();
  }

  Future<Category?> findById(int id) {
    return (select(
      categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
  }

  Future<int> createCategory({
    required String name,
    required CategoryType type,
    required String icon,
    required int color,
  }) async {
    final trimmed = await _validatedName(name, type);
    final maxOrder = categories.sortOrder.max();
    final row =
        await (selectOnly(categories)
              ..addColumns([maxOrder])
              ..where(categories.type.equalsValue(type)))
            .getSingle();
    return into(categories).insert(
      CategoriesCompanion.insert(
        name: trimmed,
        type: type,
        icon: icon,
        color: color,
        sortOrder: Value((row.read(maxOrder) ?? -1) + 1),
      ),
    );
  }

  /// 修改名稱、圖示、顏色。分類的類型（支出／收入）不能改，
  /// 否則已經用這個分類的紀錄會變成「支出用了收入分類」。
  Future<void> updateCategory(
    int id, {
    String? name,
    String? icon,
    int? color,
  }) async {
    final category = await _require(id);
    final trimmed = name == null
        ? null
        : await _validatedName(name, category.type, excludeId: id);
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value.absentIfNull(trimmed),
        icon: Value.absentIfNull(icon),
        color: Value.absentIfNull(color),
      ),
    );
  }

  /// 名稱去掉前後空白後不能是空的，也不能和**同類型**的分類重複（包含隱藏的）。
  /// 支出的「其他」和收入的「其他」可以同時存在。
  Future<String> _validatedName(
    String name,
    CategoryType type, {
    int? excludeId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('請輸入分類名稱');
    if (trimmed.length > 20) throw ArgumentError('分類名稱最多 20 個字');
    final query = select(categories)
      ..where((c) => c.type.equalsValue(type) & c.name.equals(trimmed));
    if (excludeId != null) query.where((c) => c.id.equals(excludeId).not());
    if ((await query.get()).isNotEmpty) {
      throw ArgumentError('已經有叫「$trimmed」的分類');
    }
    return trimmed;
  }

  /// 隱藏：不再出現在記帳的選單裡，舊紀錄照常顯示。
  /// 每種類型至少要留一個顯示中的分類，否則就沒辦法記帳了。
  Future<void> setHidden(int id, bool hidden) {
    return transaction(() async {
      final category = await _require(id);
      if (hidden && !await _hasOtherVisible(category)) {
        throw StateError('至少要保留一個顯示中的分類');
      }
      await (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(isHidden: Value(hidden)),
      );
    });
  }

  /// 依 [orderedIds] 的順序重新設定排序（拖拉排序用）。
  /// 一次寫入同一類型所有分類的新位置，包在交易裡，不會只改到一半。
  Future<void> reorder(CategoryType type, List<int> orderedIds) {
    return transaction(() async {
      final existing = await (select(
        categories,
      )..where((c) => c.type.equalsValue(type))).get();
      final existingIds = {for (final c in existing) c.id};
      if (orderedIds.length != existingIds.length ||
          !orderedIds.every(existingIds.contains)) {
        throw ArgumentError('排序清單必須剛好包含這個類型的所有分類');
      }
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(categories)..where((c) => c.id.equals(orderedIds[i])))
            .write(CategoriesCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// 是否有交易或預算使用這個分類。
  Future<bool> isInUse(int id) async {
    final usedByTransaction =
        await (selectOnly(transactions)
              ..addColumns([transactions.id])
              ..where(transactions.categoryId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (usedByTransaction != null) return true;
    final usedByBudget =
        await (selectOnly(budgets)
              ..addColumns([budgets.id])
              ..where(budgets.categoryId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    return usedByBudget != null;
  }

  /// 只能刪除沒有被使用的分類；被使用的分類請改用 [setHidden]。
  Future<void> deleteCategory(int id) {
    return transaction(() async {
      if (await isInUse(id)) {
        throw StateError('這個分類已有紀錄或預算，只能隱藏，不能刪除');
      }
      if (await attachedDatabase.recurringDao.usesCategory(id)) {
        throw StateError('有固定收支用到這個分類，請先修改或刪除那些固定收支');
      }
      final category = await findById(id);
      if (category == null) return;
      if (!category.isHidden && !await _hasOtherVisible(category)) {
        throw StateError('至少要保留一個顯示中的分類');
      }
      // 分類沒有紀錄，它的子分類也就不可能有紀錄，一起刪掉。
      await (delete(subcategories)..where((s) => s.categoryId.equals(id))).go();
      await (delete(categories)..where((c) => c.id.equals(id))).go();
    });
  }

  Future<Category> _require(int id) async {
    final category = await findById(id);
    if (category == null) throw StateError('找不到分類 $id，可能已被刪除');
    return category;
  }

  /// 同類型裡，除了 [category] 以外是否還有顯示中的分類。
  Future<bool> _hasOtherVisible(Category category) async {
    final other =
        await (select(categories)
              ..where(
                (c) =>
                    c.type.equalsValue(category.type) &
                    c.isHidden.equals(false) &
                    c.id.equals(category.id).not(),
              )
              ..limit(1))
            .getSingleOrNull();
    return other != null;
  }
}
