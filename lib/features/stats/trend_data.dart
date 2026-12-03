import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import 'stats_period.dart';

// 趨勢、報表、淨資產走勢的計算。和 stats_data.dart 一樣全部是純函式。
//
// 共同的規則（和「本月」分頁一致）：
// - 轉帳不算收入也不算支出。
// - 外幣依帳戶目前的匯率換成台幣（TransactionDetails.twdAmount）。

/// 一段時間的收入、支出。
class PeriodTotals {
  const PeriodTotals({this.income = 0, this.expense = 0});

  final int income;
  final int expense;

  /// 存下的錢：收入 − 支出，可能是負的。
  int get net => income - expense;

  /// 儲蓄率：存下 ÷ 收入。沒有收入時是 null（無法計算）。
  double? get savingsRate => income == 0 ? null : net / income;

  PeriodTotals operator +(PeriodTotals other) => PeriodTotals(
    income: income + other.income,
    expense: expense + other.expense,
  );
}

/// [buckets] 裡每一段的收入、支出。期間外的紀錄不算。
List<PeriodTotals> bucketTotals(
  List<TransactionDetails> entries,
  List<PeriodBucket> buckets,
) {
  final income = List.filled(buckets.length, 0);
  final expense = List.filled(buckets.length, 0);
  for (final item in entries) {
    final type = item.entry.type;
    if (type == TransactionType.transfer) continue;
    final i = bucketIndexOf(buckets, item.entry.occurredOn);
    if (i == null) continue;
    if (type == TransactionType.income) {
      income[i] += item.twdAmount;
    } else {
      expense[i] += item.twdAmount;
    }
  }
  return [
    for (var i = 0; i < buckets.length; i++)
      PeriodTotals(income: income[i], expense: expense[i]),
  ];
}

/// 全部加起來。
PeriodTotals sumTotals(Iterable<PeriodTotals> totals) =>
    totals.fold(const PeriodTotals(), (a, b) => a + b);

/// `YYYY-MM-DD` 落在第幾段；不在任何一段裡時是 null。
int? bucketIndexOf(List<PeriodBucket> buckets, String dateKey) {
  if (buckets.isEmpty) return null;
  final year = _digits(dateKey, 0, 4);
  final month = _digits(dateKey, 5, 7);
  final first = buckets.first.month;
  final i = (year - first.year) * 12 + month - first.month;
  if (i < 0 || i >= buckets.length) return null;
  final b = buckets[i];
  final day = _digits(dateKey, 8, 10);
  if (day < b.start.day || day > b.end.day) return null;
  return i;
}

/// 算平均時用哪幾段：已經過完的。還沒過完的這個月會拉低平均，所以不算；
/// 如果全部都還沒過完（例如期間只有這個月），就用已經開始的那些。
List<int> averageIndices(List<PeriodBucket> buckets, DateTime today) {
  final done = [
    for (var i = 0; i < buckets.length; i++)
      if (!buckets[i].inProgress(today)) i,
  ];
  if (done.isNotEmpty) return done;
  return [
    for (var i = 0; i < buckets.length; i++)
      if (!buckets[i].isFuture(today)) i,
  ];
}

/// [values] 在 [indices] 那幾段的平均（四捨五入）。沒有可以平均的時是 0。
int averageOf(List<int> values, List<int> indices) {
  if (indices.isEmpty) return 0;
  final sum = indices.fold(0, (s, i) => s + values[i]);
  return (sum / indices.length).round();
}

/// 單一分類（或它底下的某個子分類）每一段的金額。
List<int> categoryBucketTotals(
  List<TransactionDetails> entries,
  List<PeriodBucket> buckets,
  TransactionType type,
  int categoryId, {
  int? subcategoryId,
}) {
  final totals = List.filled(buckets.length, 0);
  for (final item in entries) {
    if (item.entry.type != type || item.entry.categoryId != categoryId) {
      continue;
    }
    if (subcategoryId != null && item.entry.subcategoryId != subcategoryId) {
      continue;
    }
    final i = bucketIndexOf(buckets, item.entry.occurredOn);
    if (i != null) totals[i] += item.twdAmount;
  }
  return totals;
}

// ───────────────────────── 分類比較 ─────────────────────────

/// 分類比較的基準。
enum CompareBase {
  /// 跟上個月比。
  lastMonth,

  /// 跟前 3 個月的平均比。
  last3Average,
}

/// 一個分類這個月和基準的差別。
class CategoryChange {
  const CategoryChange({
    required this.category,
    required this.current,
    required this.base,
  });

  final Category category;

  /// 這個月的金額。
  final int current;

  /// 基準的金額（上個月，或前 3 個月平均）。
  final int base;

  int get diff => current - base;

  /// 變化的比例；基準是 0 時是 null（「新出現」，沒辦法算百分比）。
  double? get ratio => base == 0 ? null : diff / base;
}

/// [month] 這個月每個分類的 [type] 金額，和基準比較。
///
/// 只要這個月或基準有金額就列出來。由「增加最多」排到「減少最多」。
List<CategoryChange> categoryChanges(
  List<TransactionDetails> entries,
  TransactionType type,
  DateTime month,
  CompareBase base,
) {
  final m = DateTime(month.year, month.month);
  // 第幾個月：0 是這個月，1 是上個月……
  int? offsetOf(String key) {
    final y = _digits(key, 0, 4);
    final mo = _digits(key, 5, 7);
    final offset = (m.year - y) * 12 + m.month - mo;
    final limit = base == CompareBase.lastMonth ? 1 : 3;
    return offset < 0 || offset > limit ? null : offset;
  }

  final current = <int, int>{};
  final previous = <int, int>{};
  final categories = <int, Category>{};
  for (final item in entries) {
    final category = item.category;
    if (item.entry.type != type || category == null) continue;
    final offset = offsetOf(item.entry.occurredOn);
    if (offset == null) continue;
    categories[category.id] = category;
    final map = offset == 0 ? current : previous;
    map[category.id] = (map[category.id] ?? 0) + item.twdAmount;
  }
  final divisor = base == CompareBase.lastMonth ? 1 : 3;
  final result = [
    for (final MapEntry(key: id, value: category) in categories.entries)
      CategoryChange(
        category: category,
        current: current[id] ?? 0,
        base: ((previous[id] ?? 0) / divisor).round(),
      ),
  ]..removeWhere((c) => c.current == 0 && c.base == 0);
  result.sort((a, b) {
    final byDiff = b.diff.compareTo(a.diff);
    if (byDiff != 0) return byDiff;
    final byCurrent = b.current.compareTo(a.current);
    if (byCurrent != 0) return byCurrent;
    return a.category.sortOrder.compareTo(b.category.sortOrder);
  });
  return result;
}

// ───────────────────────── 淨資產走勢 ─────────────────────────

/// 某個時間點的資產、負債（台幣）。
class NetWorthPoint {
  const NetWorthPoint({
    required this.date,
    required this.assets,
    required this.liabilities,
  });

  /// 算到哪一天為止（月底；這個月是今天）。
  final DateTime date;

  /// 餘額是正的帳戶加總。
  final int assets;

  /// 餘額是負的帳戶加總（負數）。
  final int liabilities;

  int get net => assets + liabilities;
}

/// 每一段結束時（月底，或今天）的資產、負債、淨資產。還沒開始的段落是 null。
///
/// 和帳戶頁的淨資產用同一套算法：
/// - 帳戶餘額 = 期初餘額 + 到那天為止的收入 − 支出 − 轉出 + 轉入
/// - 只算「計入總資產」的帳戶（包含已封存的）
/// - 外幣依帳戶目前的匯率換成台幣
/// - 餘額正的算資產，負的算負債
///
/// [entries] 必須從舊排到新（allEntriesProvider 就是）。
List<NetWorthPoint?> netWorthSeries(
  List<Account> accounts,
  List<TransactionDetails> entries,
  List<PeriodBucket> buckets,
  DateTime today,
) {
  final balances = {for (final a in accounts) a.id: a.initialBalance};
  final result = <NetWorthPoint?>[];
  var next = 0; // 下一筆還沒算進去的紀錄
  for (final bucket in buckets) {
    if (bucket.isFuture(today)) {
      result.add(null);
      continue;
    }
    final cutoff = bucket.end.isAfter(today) ? today : bucket.end;
    final cutoffKey = _key(cutoff);
    while (next < entries.length &&
        entries[next].entry.occurredOn.compareTo(cutoffKey) <= 0) {
      final e = entries[next].entry;
      switch (e.type) {
        case TransactionType.income:
          balances.update(
            e.accountId,
            (v) => v + e.amount,
            ifAbsent: () => e.amount,
          );
        case TransactionType.expense:
          balances.update(
            e.accountId,
            (v) => v - e.amount,
            ifAbsent: () => -e.amount,
          );
        case TransactionType.transfer:
          balances.update(
            e.accountId,
            (v) => v - e.amount,
            ifAbsent: () => -e.amount,
          );
          final to = e.toAccountId;
          if (to != null) {
            final received = e.toAmount ?? e.amount;
            balances.update(to, (v) => v + received, ifAbsent: () => received);
          }
      }
      next++;
    }
    var assets = 0;
    var liabilities = 0;
    for (final account in accounts) {
      if (!account.includeInTotal) continue;
      final value = account.twdValue(balances[account.id] ?? 0);
      if (value > 0) {
        assets += value;
      } else {
        liabilities += value;
      }
    }
    result.add(
      NetWorthPoint(date: cutoff, assets: assets, liabilities: liabilities),
    );
  }
  return result;
}

String _key(DateTime d) => toDateKey(d);

/// 把 `YYYY-MM-DD` 裡 [from]～[to] 的數字直接讀成整數。
///
/// 和 `int.parse(key.substring(...))` 結果一樣，但不用先切出新的字串。
/// 這段每筆紀錄都要跑好幾次，兩萬筆時差別很明顯（階段 14 效能測試）。
int _digits(String key, int from, int to) {
  var n = 0;
  for (var i = from; i < to; i++) {
    n = n * 10 + key.codeUnitAt(i) - 0x30;
  }
  return n;
}
