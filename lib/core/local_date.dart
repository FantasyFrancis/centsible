/// 本地日期工具。
///
/// 記帳只在意「哪一天」，不在意幾點幾分，所以資料庫存 `YYYY-MM-DD` 字串，
/// 不存含時區的時間戳記，避免換時區或夏令時間時日期跑掉。
/// 這種格式照字串排序就等於照日期排序，查詢某個月份只要比較字串大小。
library;

/// 把 [date] 轉成 `YYYY-MM-DD`，只取年月日。
String toDateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 把 `YYYY-MM-DD` 轉回本地時間午夜的 [DateTime]。
DateTime parseDateKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) {
    throw FormatException('日期格式應為 YYYY-MM-DD', key);
  }
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}

/// 某個月份的查詢範圍：[start] 含，[end] 不含（下個月 1 號）。
typedef MonthRange = ({String start, String end});

MonthRange monthRange(int year, int month) {
  // DateTime 會自動進位：第 13 個月等於隔年 1 月。
  return (
    start: toDateKey(DateTime(year, month, 1)),
    end: toDateKey(DateTime(year, month + 1, 1)),
  );
}

/// 月曆的格子：從星期日開始排，一週一列。
///
/// 回傳的長度一定是 7 的倍數。不屬於這個月的格子是 null
/// （1 號前面的空格，和最後一週月底之後的空格）。
///
/// 例如 2026 年 12 月 1 日是星期二，前面就有兩個 null（日、一）。
List<DateTime?> calendarCells(int year, int month) {
  final first = DateTime(year, month, 1);
  // DateTime 的 weekday：星期一是 1 … 星期日是 7。
  // % 7 之後星期日變成 0，剛好就是「1 號前面要空幾格」。
  final leading = first.weekday % 7;
  // 下個月的第 0 天 = 這個月的最後一天，借此算出這個月有幾天。
  final daysInMonth = DateTime(year, month + 1, 0).day;
  final cells = <DateTime?>[
    for (var i = 0; i < leading; i++) null,
    for (var d = 1; d <= daysInMonth; d++) DateTime(year, month, d),
  ];
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return cells;
}
