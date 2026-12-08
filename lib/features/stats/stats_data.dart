import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';

// 統計頁用到的計算。全部是純函式：輸入紀錄、輸出數字，
// 不碰畫面也不碰資料庫，所以可以用一般的單元測試仔細驗證。

/// 圓餅圖的一塊：一個分類在這個月的金額與佔比。
class CategorySlice {
  const CategorySlice({
    required this.category,
    required this.amount,
    required this.ratio,
  });

  final Category category;
  final int amount;

  /// 0～1 之間。所有 slice 的 ratio 加起來是 1。
  final double ratio;
}

/// 依分類加總 [type]（支出或收入）的金額，由大到小排列。
///
/// 金額相同時依分類的排序（使用者在分類管理裡排的順序），結果才固定。
/// 已隱藏的分類照樣算進來：隱藏只是不再用來記帳，那些錢確實花掉了。
List<CategorySlice> categoryBreakdown(
  List<TransactionDetails> entries,
  TransactionType type,
) {
  assert(type != TransactionType.transfer, '轉帳沒有分類，不能做分類統計');
  final amounts = <int, int>{}; // 分類 id → 金額
  final categories = <int, Category>{};
  for (final item in entries) {
    final category = item.category;
    if (item.entry.type != type || category == null) continue;
    amounts[category.id] = (amounts[category.id] ?? 0) + item.twdAmount;
    categories[category.id] = category;
  }
  final total = amounts.values.fold(0, (a, b) => a + b);
  final slices = [
    for (final MapEntry(key: id, value: amount) in amounts.entries)
      CategorySlice(
        category: categories[id]!,
        amount: amount,
        ratio: amount / total,
      ),
  ];
  slices.sort((a, b) {
    final byAmount = b.amount.compareTo(a.amount); // 由大到小
    if (byAmount != 0) return byAmount;
    final byOrder = a.category.sortOrder.compareTo(b.category.sortOrder);
    return byOrder != 0 ? byOrder : a.category.id.compareTo(b.category.id);
  });
  return slices;
}

/// 一個分類底下，某個子分類的金額與佔比。
class SubcategorySlice {
  const SubcategorySlice({
    required this.subcategory,
    required this.amount,
    required this.ratio,
  });

  /// null 代表「未指定」：記帳時沒有選子分類的那些紀錄。
  final Subcategory? subcategory;
  final int amount;

  /// 佔這個分類合計的比例，0～1。
  final double ratio;
}

/// 把 [categoryId] 這個分類的 [type] 紀錄依子分類加總。
///
/// 由大到小排列，「未指定」固定放最後。
/// 這個分類的紀錄全部都沒有子分類時，回傳空清單（只有一列「未指定 100%」沒有意義）。
List<SubcategorySlice> subcategoryBreakdown(
  List<TransactionDetails> entries,
  TransactionType type,
  int categoryId,
) {
  final amounts = <int?, int>{}; // 子分類 id（null 是未指定）→ 金額
  final subs = <int, Subcategory>{};
  for (final item in entries) {
    if (item.entry.type != type || item.category?.id != categoryId) continue;
    final sub = item.subcategory;
    amounts[sub?.id] = (amounts[sub?.id] ?? 0) + item.twdAmount;
    if (sub != null) subs[sub.id] = sub;
  }
  if (subs.isEmpty) return const [];
  final total = amounts.values.fold(0, (a, b) => a + b);
  final slices = [
    for (final MapEntry(key: id, value: amount) in amounts.entries)
      SubcategorySlice(
        subcategory: id == null ? null : subs[id],
        amount: amount,
        ratio: amount / total,
      ),
  ];
  slices.sort((a, b) {
    if (a.subcategory == null) return 1; // 未指定放最後
    if (b.subcategory == null) return -1;
    final byAmount = b.amount.compareTo(a.amount);
    if (byAmount != 0) return byAmount;
    final byOrder = a.subcategory!.sortOrder.compareTo(
      b.subcategory!.sortOrder,
    );
    return byOrder != 0
        ? byOrder
        : a.subcategory!.id.compareTo(b.subcategory!.id);
  });
  return slices;
}

/// 這個月每天 [type] 的合計。索引 0 是 1 號，長度等於這個月的天數。
List<int> dailyTotals(
  List<TransactionDetails> entries,
  TransactionType type,
  DateTime month,
) {
  final days = DateTime(month.year, month.month + 1, 0).day;
  final totals = List.filled(days, 0);
  for (final item in entries) {
    if (item.entry.type != type) continue;
    // occurredOn 是 YYYY-MM-DD，第 9～10 個字元就是日。
    final day = int.parse(item.entry.occurredOn.substring(8, 10));
    totals[day - 1] += item.twdAmount;
  }
  return totals;
}

/// 日平均要除以幾天：
/// - 過去的月份：整個月的天數
/// - 本月：到今天為止的天數（12 月 2 日就除以 2，不要被還沒到的 29 天拉低）
/// - 未來的月份：0（還沒有日子可以平均）
int elapsedDays(DateTime month, DateTime today) {
  final thisMonth = DateTime(today.year, today.month);
  final target = DateTime(month.year, month.month);
  if (target.isAfter(thisMonth)) return 0;
  if (target == thisMonth) return today.day;
  return DateTime(month.year, month.month + 1, 0).day;
}

/// 日平均（整數元，四捨五入）。沒有可以平均的日子時是 0。
int dailyAverage(List<int> daily, DateTime month, DateTime today) {
  final days = elapsedDays(month, today);
  if (days == 0) return 0;
  final sum = daily.take(days).fold(0, (a, b) => a + b);
  return (sum / days).round();
}
