import '../../data/daos/transactions_dao.dart';
import '../../data/tables.dart';

/// 收入、支出加總。轉帳只是錢從一個帳戶搬到另一個帳戶，
/// 總資產沒有變，所以不算收入也不算支出。
class Totals {
  const Totals({required this.income, required this.expense});

  final int income;
  final int expense;

  /// 結餘 = 收入 − 支出，可能是負的。
  int get net => income - expense;

  static Totals of(Iterable<TransactionDetails> items) {
    var income = 0;
    var expense = 0;
    for (final item in items) {
      switch (item.entry.type) {
        case TransactionType.income:
          income += item.twdAmount;
        case TransactionType.expense:
          expense += item.twdAmount;
        case TransactionType.transfer:
          break;
      }
    }
    return Totals(income: income, expense: expense);
  }
}

/// 同一天的紀錄。
class DayGroup {
  DayGroup(this.dateKey, this.items) : totals = Totals.of(items);

  /// `YYYY-MM-DD`
  final String dateKey;
  final List<TransactionDetails> items;
  final Totals totals;
}

/// 把已經依日期排好序的紀錄，切成一天一組，保持原本的順序。
List<DayGroup> groupByDay(List<TransactionDetails> entries) {
  final groups = <DayGroup>[];
  var start = 0;
  for (var i = 1; i <= entries.length; i++) {
    final isEnd =
        i == entries.length ||
        entries[i].entry.occurredOn != entries[start].entry.occurredOn;
    if (isEnd) {
      groups.add(
        DayGroup(entries[start].entry.occurredOn, entries.sublist(start, i)),
      );
      start = i;
    }
  }
  return groups;
}
