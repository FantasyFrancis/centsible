/// 固定收支的日期計算：純函式，不碰資料庫，方便測試各種邊界情況。
///
/// 每一次的日期是「第 k 次」算出來的，不是「上一次再加一個月」：
/// 1/31 加一個月是 2/28，再加一個月會變成 3/28，就回不去 31 號了。
/// 用第 k 次直接算，3 月還是 31 號，2 月才退到月底。
library;

import '../../core/local_date.dart';
import '../database.dart';

/// 固定收支的頻率與期間。
class Schedule {
  const Schedule({
    required this.unit,
    this.interval = 1,
    required this.day,
    this.month,
    required this.start,
    this.end,
    this.totalCount,
    this.paidBefore = 0,
  });

  /// 資料庫裡的設定。「共幾期」的結束日期儲存時已經換算好了，直接用。
  factory Schedule.of(RecurringRule rule) => Schedule(
    unit: rule.unit,
    interval: rule.interval,
    day: rule.day,
    month: rule.month,
    start: parseDateKey(rule.startDate),
    end: rule.endDate == null ? null : parseDateKey(rule.endDate!),
    totalCount: rule.totalCount,
    paidBefore: rule.paidBefore,
  );

  final RepeatUnit unit;

  /// 每幾個月／週／年一次，至少 1。
  final int interval;

  /// month：1–31，0 代表月底；week：1（星期一）–7（星期日）；year：1–31。
  final int day;

  /// 只有 year 用到：1–12。
  final int? month;

  /// 開始日期（含）。第一次是開始日期當天或之後最近的一次。
  final DateTime start;

  /// 結束日期（含）；null 代表沒有結束。
  final DateTime? end;

  /// 共幾期；null 代表結束方式是「不結束」或「到某一天」。
  /// 有設的話，[end] 要用 [resolved] 換算成最後一期的日期。
  final int? totalCount;

  /// 「共幾期」裡，開始日期以前、在 App 以外已經繳了幾期。
  final int paidBefore;

  /// 從開始日期起，App 要記幾次：總期數扣掉已繳的。
  int? get countFromStart =>
      totalCount == null ? null : totalCount! - paidBefore;

  /// 設了「共幾期」時，把 [end] 換成最後一期的日期；其他情況原樣回傳。
  /// 期數不合理（例如已繳超過總期數）時也原樣回傳，交給 [validate] 報錯。
  Schedule resolved() {
    final n = countFromStart;
    if (n == null || n < 1 || n > maxCount) return this;
    return Schedule(
      unit: unit,
      interval: interval,
      day: day,
      month: month,
      start: start,
      end: nthOccurrence(this, n),
      totalCount: totalCount,
      paidBefore: paidBefore,
    );
  }

  /// 「共幾期」最多幾期。
  static const maxCount = 999;

  /// 檢查設定是否合理，錯誤訊息是中文，可以直接顯示。
  void validate() {
    if (interval < 1 || interval > 99) throw ArgumentError('間隔要在 1 到 99 之間');
    switch (unit) {
      case RepeatUnit.month:
        if (day < 0 || day > 31) throw ArgumentError('日期要在 1 到 31 號之間');
      case RepeatUnit.week:
        if (day < 1 || day > 7) throw ArgumentError('請選擇星期幾');
      case RepeatUnit.year:
        if (month == null || month! < 1 || month! > 12) {
          throw ArgumentError('請選擇月份');
        }
        if (day < 1 || day > 31) throw ArgumentError('日期要在 1 到 31 號之間');
    }
    if (totalCount != null) {
      if (totalCount! < 1 || totalCount! > maxCount) {
        throw ArgumentError('期數要在 1 到 $maxCount 之間');
      }
      if (paidBefore < 0) throw ArgumentError('已繳期數不能是負的');
      if (paidBefore >= totalCount!) {
        throw ArgumentError('已繳期數要少於總期數');
      }
    } else if (paidBefore != 0) {
      throw ArgumentError('只有設定共幾期時，才能填已繳期數');
    }
    if (end != null && end!.isBefore(start)) {
      throw ArgumentError('結束日期不能早於開始日期');
    }
  }
}

/// [from] 當天或之後（也不早於開始日期）最近的一次；超過結束日期回傳 null。
DateTime? occurrenceOnOrAfter(Schedule s, DateTime from) {
  final target = _dateOnly(from.isBefore(s.start) ? s.start : from);
  DateTime result;
  switch (s.unit) {
    case RepeatUnit.month:
      final base = _monthIndex(s.start);
      // 先估計大概是第幾次，再往後找第一個不早於 target 的。
      var k = ((_monthIndex(target) - base) ~/ s.interval - 1).clamp(
        0,
        1 << 30,
      );
      while (true) {
        final candidate = _monthDate(base + k * s.interval, s.day);
        if (!candidate.isBefore(target) && !candidate.isBefore(s.start)) {
          result = candidate;
          break;
        }
        k++;
      }
    case RepeatUnit.week:
      // 開始日期當天或之後的第一個「星期 day」。DateTime.weekday：星期一是 1。
      final first = _addDays(s.start, (s.day - s.start.weekday) % 7);
      final step = 7 * s.interval;
      var k = (_daysBetween(first, target) ~/ step).clamp(0, 1 << 30);
      while (_addDays(first, k * step).isBefore(target)) {
        k++;
      }
      result = _addDays(first, k * step);
    case RepeatUnit.year:
      var k = ((target.year - s.start.year) ~/ s.interval - 1).clamp(
        0,
        1 << 30,
      );
      while (true) {
        final year = s.start.year + k * s.interval;
        final candidate = DateTime(
          year,
          s.month!,
          _clampDay(year, s.month!, s.day),
        );
        if (!candidate.isBefore(target) && !candidate.isBefore(s.start)) {
          result = candidate;
          break;
        }
        k++;
      }
  }
  if (s.end != null && result.isAfter(s.end!)) return null;
  return result;
}

/// [date] 之後（不含當天）的下一次。
DateTime? occurrenceAfter(Schedule s, DateTime date) =>
    occurrenceOnOrAfter(s, _addDays(_dateOnly(date), 1));

/// 從開始日期起的第 [n] 次（第 1 次是開始日期當天或之後最近的一次）。
/// 不管結束日期：用來從「共幾期」算出結束日期。
DateTime nthOccurrence(Schedule s, int n) {
  if (n < 1) throw ArgumentError.value(n, 'n', '至少是 1');
  final open = Schedule(
    unit: s.unit,
    interval: s.interval,
    day: s.day,
    month: s.month,
    start: s.start,
  );
  var date = occurrenceOnOrAfter(open, s.start)!;
  for (var i = 1; i < n; i++) {
    date = occurrenceAfter(open, date)!;
  }
  return date;
}

/// [from] 到 [to]（都含）之間的每一次。
List<DateTime> occurrencesBetween(Schedule s, DateTime from, DateTime to) {
  final result = <DateTime>[];
  var next = occurrenceOnOrAfter(s, from);
  while (next != null && !next.isAfter(to)) {
    result.add(next);
    next = occurrenceAfter(s, next);
  }
  return result;
}

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// 頻率的文字，例如「每月 5 號」「每 3 個月月底」「每 2 週星期一」「每年 3 月 15 號」。
String scheduleLabel(RepeatUnit unit, int interval, int day, int? month) {
  switch (unit) {
    case RepeatUnit.month:
      final dayText = day == 0 ? '月底' : ' $day 號';
      return interval == 1 ? '每月$dayText' : '每 $interval 個月$dayText';
    case RepeatUnit.week:
      final weekday = '星期${_weekdays[(day - 1).clamp(0, 6)]}';
      return interval == 1 ? '每週$weekday' : '每 $interval 週$weekday';
    case RepeatUnit.year:
      final date = '$month 月 $day 號';
      return interval == 1 ? '每年 $date' : '每 $interval 年 $date';
  }
}

/// 某個月有幾天。下個月的第 0 天 = 這個月的最後一天。
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

int _clampDay(int year, int month, int day) {
  final last = daysInMonth(year, month);
  return day == 0 || day > last ? last : day;
}

int _monthIndex(DateTime d) => d.year * 12 + d.month - 1;

DateTime _monthDate(int index, int day) {
  final year = index ~/ 12;
  final month = index % 12 + 1;
  return DateTime(year, month, _clampDay(year, month, day));
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// 用建構子加天數，不用 add(Duration)：遇到夏令時間，一天不一定是 24 小時。
DateTime _addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
