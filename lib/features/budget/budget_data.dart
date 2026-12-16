import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';

// 預算的計算：純函式，輸入預算、這個月的紀錄、還沒到期的固定支出，輸出每一列的數字。

/// 預算的一列：每月總預算，或某個分類的預算。金額都是台幣。
class BudgetLine {
  const BudgetLine({
    required this.category,
    required this.budget,
    required this.spent,
    required this.upcoming,
  });

  /// null 是每月總預算。
  final Category? category;
  final int budget;

  /// 這個月已經花的。
  final int spent;

  /// 這個月還沒到期、會自動記入的固定支出。
  final int upcoming;

  /// 還能花多少：預算－已花－還沒到期的固定支出。可能是負的（超支）。
  int get left => budget - spent - upcoming;

  /// 已花佔預算的比例（可能超過 1）。
  double get spentRatio => spent / budget;

  /// 已花＋固定支出佔預算的比例（可能超過 1）。
  double get committedRatio => (spent + upcoming) / budget;
}

/// 這個月已經過了多少（0～1）：本月是「今天是第幾天÷這個月幾天」，
/// 過去的月份是 1，未來的月份是 0。
double monthElapsed(DateTime month, DateTime today) {
  final thisMonth = DateTime(today.year, today.month);
  final target = DateTime(month.year, month.month);
  if (target.isBefore(thisMonth)) return 1;
  if (target.isAfter(thisMonth)) return 0;
  return today.day / DateTime(today.year, today.month + 1, 0).day;
}

/// 花得比日子快：已花的比例比月份過去的比例多 10% 以上（而且還沒超支）。
/// 例如 12 月 15 日（過了 48%）已經花了 60%。
bool spendingTooFast(BudgetLine line, double elapsed) =>
    line.left >= 0 && line.spentRatio > elapsed + 0.1;

/// 依預算算出每一列。第一個元素是總預算（沒設時是 null），後面是分類預算，
/// 依分類的排序。分類找不到的預算（理論上不會發生）略過。
({BudgetLine? total, List<BudgetLine> categories}) budgetLines({
  required List<Budget> budgets,
  required List<TransactionDetails> entries,
  required List<Category> categories,
  required Map<int?, int> upcoming,
}) {
  final spentBy = <int, int>{};
  var spentTotal = 0;
  for (final item in entries) {
    if (item.entry.type != TransactionType.expense) continue;
    spentTotal += item.twdAmount;
    final id = item.category?.id;
    if (id != null) spentBy[id] = (spentBy[id] ?? 0) + item.twdAmount;
  }
  final upcomingTotal = upcoming.values.fold(0, (a, b) => a + b);
  final byId = {for (final c in categories) c.id: c};

  BudgetLine? total;
  final lines = <BudgetLine>[];
  for (final b in budgets) {
    final id = b.categoryId;
    if (id == null) {
      total = BudgetLine(
        category: null,
        budget: b.amount,
        spent: spentTotal,
        upcoming: upcomingTotal,
      );
      continue;
    }
    final category = byId[id];
    if (category == null) continue;
    lines.add(
      BudgetLine(
        category: category,
        budget: b.amount,
        spent: spentBy[id] ?? 0,
        upcoming: upcoming[id] ?? 0,
      ),
    );
  }
  lines.sort((a, b) {
    final c = a.category!.sortOrder.compareTo(b.category!.sortOrder);
    return c != 0 ? c : a.category!.id.compareTo(b.category!.id);
  });
  return (total: total, categories: lines);
}
