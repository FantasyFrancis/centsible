/// 記住上一次的計算結果：這次的輸入和上次完全一樣時，直接回傳上次的結果，不重算。
///
/// 為什麼需要（階段 14 效能測試）：趨勢分頁每次重畫（點一根長條、切換選項）
/// 都會把四張圖的資料重新算一遍，每張都要掃過全部紀錄。兩萬筆紀錄時，
/// 點一下要 86 毫秒才畫得出來，超過一格畫面的 16 毫秒，看起來會卡。
/// 其實點長條只改了「選到哪一根」，資料根本沒變，不必重算。
///
/// 輸入怎麼比：
/// - 用 `identical`（同一個物件）或 `==`（值相等）。
/// - 紀錄清單（`List`）的 `==` 就是比是不是同一個物件。資料庫有變動時，
///   Riverpod 會給一份新的清單，這時一定會重算；沒變動時是同一份，就不重算。
///
/// ```dart
/// final _totals = Memo<List<PeriodTotals>>();
/// final totals = _totals([entries, buckets], () => bucketTotals(entries, buckets));
/// ```
class Memo<T> {
  List<Object?>? _inputs;
  late T _value;

  /// 測試用：實際算了幾次。
  int computeCount = 0;

  T call(List<Object?> inputs, T Function() compute) {
    final last = _inputs;
    if (last != null && _same(last, inputs)) return _value;
    _inputs = List.of(inputs);
    computeCount++;
    return _value = compute();
  }

  static bool _same(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) && a[i] != b[i]) return false;
    }
    return true;
  }
}
