import 'package:drift/drift.dart';

import '../database.dart';

part 'subcategories_dao.g.dart';

/// 子分類的新增、修改、隱藏、排序、刪除。規則和主分類一樣：
/// - 名稱去掉前後空白，最多 20 個字，同一個主分類底下不能重複（隱藏的也算）
/// - 已經有紀錄用到的子分類只能隱藏，不能刪除
///
/// 和主分類不同的是：子分類可以全部隱藏，因為記帳時本來就可以不選子分類。
@DriftAccessor(tables: [Subcategories, Transactions])
class SubcategoriesDao extends DatabaseAccessor<AppDatabase>
    with _$SubcategoriesDaoMixin {
  SubcategoriesDao(super.attachedDatabase);

  /// 所有子分類（包含隱藏的），依主分類分組、照排序排列。
  /// 畫面通常一次需要好幾個主分類的子分類，一次查完比每個主分類各查一次簡單。
  Stream<Map<int, List<Subcategory>>> watchAllGrouped() {
    final query = select(subcategories)
      ..orderBy([
        (s) => OrderingTerm(expression: s.sortOrder),
        (s) => OrderingTerm(expression: s.id),
      ]);
    return query.watch().map((list) {
      final grouped = <int, List<Subcategory>>{};
      for (final s in list) {
        (grouped[s.categoryId] ??= []).add(s);
      }
      return grouped;
    });
  }

  Future<Subcategory?> findById(int id) {
    return (select(
      subcategories,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
  }

  Future<int> createSubcategory({
    required int categoryId,
    required String name,
  }) async {
    final trimmed = await _validatedName(name, categoryId);
    final maxOrder = subcategories.sortOrder.max();
    final row =
        await (selectOnly(subcategories)
              ..addColumns([maxOrder])
              ..where(subcategories.categoryId.equals(categoryId)))
            .getSingle();
    return into(subcategories).insert(
      SubcategoriesCompanion.insert(
        categoryId: categoryId,
        name: trimmed,
        sortOrder: Value((row.read(maxOrder) ?? -1) + 1),
      ),
    );
  }

  Future<void> rename(int id, String name) async {
    final current = await _require(id);
    final trimmed = await _validatedName(
      name,
      current.categoryId,
      exceptId: id,
    );
    await (update(subcategories)..where((s) => s.id.equals(id))).write(
      SubcategoriesCompanion(name: Value(trimmed)),
    );
  }

  Future<void> setHidden(int id, bool hidden) async {
    await _require(id);
    await (update(subcategories)..where((s) => s.id.equals(id))).write(
      SubcategoriesCompanion(isHidden: Value(hidden)),
    );
  }

  /// 依 [orderedIds] 的順序重新排列某個主分類的子分類。
  /// 清單必須剛好是這個主分類的所有子分類（包含隱藏的）。
  Future<void> reorder(int categoryId, List<int> orderedIds) {
    return transaction(() async {
      final existing = await (select(
        subcategories,
      )..where((s) => s.categoryId.equals(categoryId))).get();
      final existingIds = existing.map((s) => s.id).toSet();
      if (orderedIds.length != existingIds.length ||
          !orderedIds.every(existingIds.contains)) {
        throw ArgumentError('排序清單必須剛好包含這個分類的所有子分類');
      }
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(subcategories)..where((s) => s.id.equals(orderedIds[i])))
            .write(SubcategoriesCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// 是否有紀錄用到這個子分類。
  Future<bool> isInUse(int id) async {
    final used =
        await (selectOnly(transactions)
              ..addColumns([transactions.id])
              ..where(transactions.subcategoryId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    return used != null;
  }

  /// 只能刪除沒有紀錄的子分類；有紀錄的請改用 [setHidden]。
  Future<void> deleteSubcategory(int id) {
    return transaction(() async {
      if (await isInUse(id)) {
        throw StateError('這個子分類已有紀錄，只能隱藏，不能刪除');
      }
      if (await attachedDatabase.recurringDao.usesSubcategory(id)) {
        throw StateError('有固定收支用到這個子分類，請先修改或刪除那些固定收支');
      }
      await (delete(subcategories)..where((s) => s.id.equals(id))).go();
    });
  }

  Future<Subcategory> _require(int id) async {
    final sub = await findById(id);
    if (sub == null) throw StateError('找不到子分類 $id，可能已被刪除');
    return sub;
  }

  Future<String> _validatedName(
    String name,
    int categoryId, {
    int? exceptId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('請輸入子分類名稱');
    if (trimmed.length > 20) throw ArgumentError('子分類名稱最多 20 個字');
    final query = select(subcategories)
      ..where((s) => s.categoryId.equals(categoryId) & s.name.equals(trimmed));
    if (exceptId != null) query.where((s) => s.id.equals(exceptId).not());
    if (await query.getSingleOrNull() != null) {
      throw ArgumentError('這個分類底下已經有「$trimmed」');
    }
    return trimmed;
  }
}
