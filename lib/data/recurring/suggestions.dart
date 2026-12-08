/// 從現有的紀錄找出「可能是固定收支」的項目：純函式，不碰資料庫。
///
/// 只是建議，使用者一項一項決定要不要建立。判斷方式：
/// 1. 把最近 12 個月的紀錄依「類型、帳戶、轉入帳戶、分類、子分類、備註」分組
/// 2. 一組要符合全部條件才算：
///    - 至少 4 個月有出現，而且從第一次到最後一次之間，七成以上的月份都有
///    - 大部分月份（3/4 以上）剛好出現一次：午餐這種一個月很多次的就不算
///    - 日期穩定：3/4 以上落在同一天的前後 3 天內
///    - 最近 45 天內還有出現：已經停掉的訂閱不算
/// 3. 已經有固定收支（類型、帳戶、分類都相同）的不再建議
library;

import '../../core/local_date.dart';
import '../database.dart';

/// 一項建議。欄位可以直接帶進固定收支的表單。
class RecurringSuggestion {
  const RecurringSuggestion({
    required this.type,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    this.subcategoryId,
    required this.note,
    required this.amount,
    required this.day,
    required this.months,
    required this.lastDate,
    required this.amountVaries,
  });

  final TransactionType type;
  final int accountId;
  final int? toAccountId;
  final int? categoryId;
  final int? subcategoryId;
  final String note;

  /// 最近一次的金額（帳戶的單位）。
  final int amount;

  /// 每月幾號；0 代表月底。
  final int day;

  /// 最近 12 個月裡有幾個月出現。
  final int months;

  /// 最近一次的日期。
  final DateTime lastDate;

  /// 每次的金額不一樣（例如電費），建議設成「到期時先讓我確認」。
  final bool amountVaries;
}

typedef _Key = (TransactionType, int, int?, int?, int?, String);

List<RecurringSuggestion> suggestRecurring(
  List<TransactionEntry> entries,
  List<RecurringRule> existingRules,
  DateTime today,
) {
  final since = toDateKey(DateTime(today.year - 1, today.month, today.day + 1));
  final recent = DateTime(today.year, today.month, today.day - 45);

  final groups = <_Key, List<TransactionEntry>>{};
  for (final e in entries) {
    if (e.occurredOn.compareTo(since) < 0) continue;
    final key = (
      e.type,
      e.accountId,
      e.toAccountId,
      e.categoryId,
      e.subcategoryId,
      e.note.trim(),
    );
    groups.putIfAbsent(key, () => []).add(e);
  }

  final result = <RecurringSuggestion>[];
  for (final MapEntry(key: key, value: list) in groups.entries) {
    final (type, accountId, toAccountId, categoryId, subcategoryId, note) = key;
    if (existingRules.any(
      (r) =>
          r.type == type &&
          r.accountId == accountId &&
          r.toAccountId == toAccountId &&
          r.categoryId == categoryId &&
          r.subcategoryId == subcategoryId,
    )) {
      continue;
    }

    list.sort((a, b) => a.occurredOn.compareTo(b.occurredOn));
    final byMonth = <String, List<TransactionEntry>>{};
    for (final e in list) {
      byMonth.putIfAbsent(e.occurredOn.substring(0, 7), () => []).add(e);
    }
    final months = byMonth.length;
    if (months < 4) continue;

    final first = parseDateKey(list.first.occurredOn);
    final last = parseDateKey(list.last.occurredOn);
    final span = (last.year - first.year) * 12 + last.month - first.month + 1;
    if (months < span * 0.7) continue;
    if (last.isBefore(recent)) continue;

    final singles = [
      for (final m in byMonth.values)
        if (m.length == 1) m.single,
    ];
    if (singles.length < months * 0.75) continue;

    final dates = [for (final e in singles) parseDateKey(e.occurredOn)];
    final allMonthEnd = dates.every(
      (d) => d.day == DateTime(d.year, d.month + 1, 0).day,
    );
    final days = [for (final d in dates) d.day]..sort();
    final median = days[days.length ~/ 2];
    final near = days.where((d) => (d - median).abs() <= 3).length;
    if (!allMonthEnd && near < days.length * 0.75) continue;

    // 金額：最常出現的那個金額佔不到一半，就當作每次不同。
    final counts = <int, int>{};
    for (final e in list) {
      counts[e.amount] = (counts[e.amount] ?? 0) + 1;
    }
    final mostCommon = counts.values.reduce((a, b) => a > b ? a : b);

    result.add(
      RecurringSuggestion(
        type: type,
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
        subcategoryId: subcategoryId,
        note: note,
        amount: list.last.amount,
        day: allMonthEnd ? 0 : median,
        months: months,
        lastDate: last,
        amountVaries: mostCommon < list.length / 2,
      ),
    );
  }
  result.sort((a, b) {
    final c = b.months.compareTo(a.months);
    return c != 0 ? c : b.amount.compareTo(a.amount);
  });
  return result;
}
