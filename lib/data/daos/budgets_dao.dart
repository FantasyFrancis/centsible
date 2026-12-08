import 'package:drift/drift.dart';

import '../database.dart';

part 'budgets_dao.g.dart';

@DriftAccessor(tables: [Budgets])
class BudgetsDao extends DatabaseAccessor<AppDatabase> with _$BudgetsDaoMixin {
  BudgetsDao(super.attachedDatabase);

  Stream<List<Budget>> watchAll() => select(budgets).watch();

  /// 設定預算：[categoryId] 為 null 時設定每月總預算。
  /// 已經有就更新金額，沒有就新增（俗稱 upsert）。
  Future<void> setBudget({int? categoryId, required int amount}) {
    if (amount <= 0) throw ArgumentError('預算必須大於 0');
    return transaction(() async {
      final updated =
          await (update(budgets)..where((b) => _matches(b, categoryId))).write(
            BudgetsCompanion(amount: Value(amount)),
          );
      if (updated == 0) {
        await into(budgets).insert(
          BudgetsCompanion.insert(
            categoryId: Value(categoryId),
            amount: amount,
          ),
        );
      }
    });
  }

  Future<void> removeBudget({int? categoryId}) {
    return (delete(budgets)..where((b) => _matches(b, categoryId))).go();
  }

  Expression<bool> _matches($BudgetsTable b, int? categoryId) {
    return categoryId == null
        ? b.categoryId.isNull()
        : b.categoryId.equals(categoryId);
  }
}
