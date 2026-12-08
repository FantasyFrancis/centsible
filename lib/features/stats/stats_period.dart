import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/local_date.dart';
import '../../providers.dart';

// 統計的「期間」：趨勢和報表分頁共用。
// 期間可以是近 12 個月、某一年、全部，或自訂的起訖日期（可以選到某一天）。
// 期間再切成一個月一段（PeriodBucket），頭尾不滿一個月的段落另外標記。

enum PeriodKind { last12, year, all, custom }

/// 一段期間：[start]、[end] 都包含在內，只有年月日。
class StatsPeriod {
  StatsPeriod._(this.kind, this.start, this.end)
    : startKey = toDateKey(start),
      endKey = toDateKey(end);

  /// 近 12 個月：包含這個月，往前共 12 個月。
  factory StatsPeriod.last12(DateTime today) => StatsPeriod._(
    PeriodKind.last12,
    DateTime(today.year, today.month - 11, 1),
    _lastDay(today.year, today.month),
  );

  /// 某一年的 1 月 1 日到 12 月 31 日。
  factory StatsPeriod.year(int year) => StatsPeriod._(
    PeriodKind.year,
    DateTime(year, 1, 1),
    DateTime(year, 12, 31),
  );

  /// 全部：從第一筆紀錄的那個月，到這個月底。
  factory StatsPeriod.all(DateTime first, DateTime today) {
    final start = DateTime(first.year, first.month, 1);
    final end = _lastDay(today.year, today.month);
    return StatsPeriod._(
      PeriodKind.all,
      start.isAfter(end) ? DateTime(today.year, today.month, 1) : start,
      end,
    );
  }

  /// 自訂：起訖日期，順序顛倒時自動對調。
  factory StatsPeriod.custom(DateTime a, DateTime b) {
    final x = DateTime(a.year, a.month, a.day);
    final y = DateTime(b.year, b.month, b.day);
    return x.isAfter(y)
        ? StatsPeriod._(PeriodKind.custom, y, x)
        : StatsPeriod._(PeriodKind.custom, x, y);
  }

  final PeriodKind kind;
  final DateTime start;
  final DateTime end;

  /// 起訖的 `YYYY-MM-DD`。建立時算好一次：[containsKey] 每筆紀錄都會呼叫，
  /// 不要每次都重新組字串（階段 14 效能測試）。
  final String startKey;
  final String endKey;

  /// `YYYY-MM-DD` 的日期在不在這段期間裡（字串比大小就是日期比大小）。
  bool containsKey(String dateKey) =>
      dateKey.compareTo(startKey) >= 0 && dateKey.compareTo(endKey) <= 0;

  /// 起訖都是整月時，用月份表示；否則寫到日。
  ///
  /// - `2026年`（某一年）
  /// - `2025年12月 – 2026年11月`
  /// - `2026年3月15日 – 6月10日`（同一年時，結束日期省略年份）
  String get rangeText {
    if (kind == PeriodKind.year) return '${start.year}年';
    final wholeMonths =
        start.day == 1 && end.day == _lastDay(end.year, end.month).day;
    if (wholeMonths) {
      final from = '${start.year}年${start.month}月';
      if (start.year == end.year && start.month == end.month) return from;
      final to = start.year == end.year
          ? '${end.month}月'
          : '${end.year}年${end.month}月';
      return '$from – $to';
    }
    final from = '${start.year}年${start.month}月${start.day}日';
    final to = start.year == end.year
        ? '${end.month}月${end.day}日'
        : '${end.year}年${end.month}月${end.day}日';
    return '$from – $to';
  }

  /// 依月份切段。
  List<PeriodBucket> get buckets {
    final result = <PeriodBucket>[];
    var month = DateTime(start.year, start.month);
    while (!month.isAfter(end)) {
      final last = _lastDay(month.year, month.month);
      result.add(
        PeriodBucket(
          month: month,
          start: month.isBefore(start) ? start : month,
          end: last.isAfter(end) ? end : last,
        ),
      );
      month = DateTime(month.year, month.month + 1);
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      other is StatsPeriod &&
      other.kind == kind &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(kind, start, end);
}

/// 期間裡的一個月。頭尾的月份可能不滿一個月（自訂期間從 3/15 開始時，3 月只有 3/15–3/31）。
class PeriodBucket {
  const PeriodBucket({
    required this.month,
    required this.start,
    required this.end,
  });

  /// 這一段屬於哪個月（日固定是 1 號）。
  final DateTime month;
  final DateTime start;
  final DateTime end;

  /// 期間的頭尾，只有那個月的一部分。
  bool get partial =>
      start.day != 1 || end.day != _lastDay(month.year, month.month).day;

  /// 到 [today] 為止還沒過完（例如這個月）。
  bool inProgress(DateTime today) => end.isAfter(today);

  /// 還沒開始（整段都在未來）。
  bool isFuture(DateTime today) => start.isAfter(today);

  /// 表格上的名稱：`2026年3月`；不滿一個月時 `2026/3/15–3/31`。
  String get label => partial
      ? '${month.year}/${month.month}/${start.day}–${month.month}/${end.day}'
      : '${month.year}年${month.month}月';

  /// 圖表下方的短標籤：`3月`；期間的第一段和每年 1 月，第二行加上年份。
  String axisLabel({required bool first}) => first || month.month == 1
      ? '${month.month}月\n${month.year}'
      : '${month.month}月';
}

DateTime _lastDay(int year, int month) => DateTime(year, month + 1, 0);

/// 趨勢和報表目前看的期間。預設是近 12 個月。
class StatsPeriodNotifier extends Notifier<StatsPeriod> {
  @override
  StatsPeriod build() => StatsPeriod.last12(ref.watch(todayProvider));

  void set(StatsPeriod period) => state = period;
}

final statsPeriodProvider = NotifierProvider<StatsPeriodNotifier, StatsPeriod>(
  StatsPeriodNotifier.new,
);
