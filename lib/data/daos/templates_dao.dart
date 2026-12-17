import 'package:drift/drift.dart';

import '../database.dart';

part 'templates_dao.g.dart';

/// 常用範本（階段 19）。
@DriftAccessor(tables: [QuickTemplates])
class TemplatesDao extends DatabaseAccessor<AppDatabase>
    with _$TemplatesDaoMixin {
  TemplatesDao(super.attachedDatabase);

  /// 最多幾個範本。新增紀錄畫面上一排放得下、又不會多到找不到。
  static const maxCount = 30;

  Stream<List<QuickTemplate>> watchAll() =>
      (select(quickTemplates)..orderBy([
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.id),
          ]))
          .watch();

  /// 新增範本，放在最後面。欄位的檢查和新增紀錄完全一樣。
  Future<int> createTemplate({
    required String name,
    required TransactionType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? toAmount,
    int? categoryId,
    int? subcategoryId,
    String note = '',
  }) {
    return transaction(() async {
      final count = await quickTemplates.count().getSingle();
      if (count >= maxCount) throw StateError('常用範本最多 $maxCount 個');
      final row = await attachedDatabase.transactionsDao.validatedRow(
        type: type,
        amount: amount,
        accountId: accountId,
        toAccountId: toAccountId,
        toAmount: toAmount,
        categoryId: categoryId,
        subcategoryId: subcategoryId,
        date: DateTime.now(),
        note: note,
      );
      final maxOrder = quickTemplates.sortOrder.max();
      final last = await (selectOnly(
        quickTemplates,
      )..addColumns([maxOrder])).map((r) => r.read(maxOrder)).getSingleOrNull();
      return into(quickTemplates).insert(
        QuickTemplatesCompanion.insert(
          name: _validatedName(name),
          type: row.type.value,
          amount: row.amount.value,
          accountId: row.accountId.value,
          toAccountId: row.toAccountId,
          toAmount: row.toAmount,
          categoryId: row.categoryId,
          subcategoryId: row.subcategoryId,
          note: row.note,
          sortOrder: Value((last ?? -1) + 1),
        ),
      );
    });
  }

  /// 改名稱和金額。其他欄位（分類、帳戶）要改的話，刪掉再存一次。
  Future<void> updateTemplate(
    int id, {
    required String name,
    required int amount,
  }) {
    if (amount <= 0) throw ArgumentError('金額必須大於 0');
    return (update(quickTemplates)..where((t) => t.id.equals(id))).write(
      QuickTemplatesCompanion(
        name: Value(_validatedName(name)),
        amount: Value(amount),
      ),
    );
  }

  Future<void> deleteTemplate(int id) =>
      (delete(quickTemplates)..where((t) => t.id.equals(id))).go();

  /// 依 [orderedIds] 的順序重新排列。
  Future<void> reorder(List<int> orderedIds) {
    return transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(quickTemplates)..where((t) => t.id.equals(orderedIds[i])))
            .write(QuickTemplatesCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// 用範本記一筆，回傳新紀錄的編號（給「復原」用）。
  Future<int> record(QuickTemplate t, DateTime date) {
    return attachedDatabase.transactionsDao.addEntry(
      type: t.type,
      amount: t.amount,
      accountId: t.accountId,
      toAccountId: t.toAccountId,
      toAmount: t.toAmount,
      categoryId: t.categoryId,
      subcategoryId: t.subcategoryId,
      date: date,
      note: t.note,
    );
  }

  static String _validatedName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('請輸入範本名稱');
    if (trimmed.length > 20) throw ArgumentError('範本名稱最多 20 個字');
    return trimmed;
  }
}
