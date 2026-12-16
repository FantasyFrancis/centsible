import 'package:centsible/core/local_date.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:centsible/data/tables.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime d(String key) => parseDateKey(key);
  List<String> keys(List<DateTime> dates) => [
    for (final x in dates) toDateKey(x),
  ];

  group('每月', () {
    test('每月 5 號：開始日期之後的第一次', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        day: 5,
        start: d('2026-12-02'),
      );
      expect(toDateKey(occurrenceOnOrAfter(s, d('2026-12-02'))!), '2026-12-05');
      expect(toDateKey(occurrenceOnOrAfter(s, d('2026-12-05'))!), '2026-12-05');
      expect(toDateKey(occurrenceAfter(s, d('2026-12-05'))!), '2027-01-05');
    });

    test('31 號：沒有 31 號的月份記在月底，之後回到 31 號', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        day: 31,
        start: d('2027-01-01'),
      );
      expect(keys(occurrencesBetween(s, d('2027-01-01'), d('2027-05-31'))), [
        '2027-01-31',
        '2027-02-28',
        '2027-03-31',
        '2027-04-30',
        '2027-05-31',
      ]);
    });

    test('閏年的 2 月 29 號', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        day: 30,
        start: d('2028-01-15'),
      );
      expect(toDateKey(occurrenceAfter(s, d('2028-01-30'))!), '2028-02-29');
    });

    test('月底（day = 0）', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        day: 0,
        start: d('2027-01-01'),
      );
      expect(keys(occurrencesBetween(s, d('2027-01-01'), d('2027-03-31'))), [
        '2027-01-31',
        '2027-02-28',
        '2027-03-31',
      ]);
    });

    test('每 3 個月：從開始的那個月算起', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        interval: 3,
        day: 10,
        start: d('2026-11-20'),
      );
      // 11/10 在開始日期之前，第一次是 2 月。
      expect(keys(occurrencesBetween(s, d('2026-01-01'), d('2027-12-31'))), [
        '2027-02-10',
        '2027-05-10',
        '2027-08-10',
        '2027-11-10',
      ]);
    });

    test('從很久以後查起也正確（不是一次一次往後加）', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        interval: 2,
        day: 31,
        start: d('2020-01-31'),
      );
      expect(toDateKey(occurrenceOnOrAfter(s, d('2030-02-01'))!), '2030-03-31');
    });
  });

  group('每週', () {
    test('每週一', () {
      // 2026-12-02 是星期三
      final s = Schedule(unit: RepeatUnit.week, day: 1, start: d('2026-12-02'));
      expect(keys(occurrencesBetween(s, d('2026-12-01'), d('2026-12-21'))), [
        '2026-12-07',
        '2026-12-14',
        '2026-12-21',
      ]);
    });

    test('每 2 週星期三：開始當天就是第一次', () {
      final s = Schedule(
        unit: RepeatUnit.week,
        interval: 2,
        day: 3,
        start: d('2026-12-02'),
      );
      expect(keys(occurrencesBetween(s, d('2026-12-02'), d('2026-12-31'))), [
        '2026-12-02',
        '2026-12-16',
        '2026-12-30',
      ]);
      expect(toDateKey(occurrenceOnOrAfter(s, d('2026-12-03'))!), '2026-12-16');
    });
  });

  group('每年', () {
    test('每年 3 月 15 號', () {
      final s = Schedule(
        unit: RepeatUnit.year,
        day: 15,
        month: 3,
        start: d('2026-12-02'),
      );
      expect(toDateKey(occurrenceOnOrAfter(s, d('2026-12-02'))!), '2027-03-15');
      expect(toDateKey(occurrenceAfter(s, d('2027-03-15'))!), '2028-03-15');
    });

    test('2 月 29 號：平年記在 2 月 28 號', () {
      final s = Schedule(
        unit: RepeatUnit.year,
        day: 29,
        month: 2,
        start: d('2027-01-01'),
      );
      expect(keys(occurrencesBetween(s, d('2027-01-01'), d('2029-12-31'))), [
        '2027-02-28',
        '2028-02-29',
        '2029-02-28',
      ]);
    });
  });

  test('結束日期（含）之後沒有了', () {
    final s = Schedule(
      unit: RepeatUnit.month,
      day: 5,
      start: d('2026-12-01'),
      end: d('2027-02-05'),
    );
    expect(keys(occurrencesBetween(s, d('2026-12-01'), d('2027-12-31'))), [
      '2026-12-05',
      '2027-01-05',
      '2027-02-05',
    ]);
    expect(occurrenceAfter(s, d('2027-02-05')), isNull);
  });

  test('檢查設定', () {
    final start = d('2026-12-01');
    expect(
      () => Schedule(unit: RepeatUnit.month, day: 32, start: start).validate(),
      throwsArgumentError,
    );
    expect(
      () => Schedule(unit: RepeatUnit.week, day: 0, start: start).validate(),
      throwsArgumentError,
    );
    expect(
      () => Schedule(unit: RepeatUnit.year, day: 1, start: start).validate(),
      throwsArgumentError,
    );
    expect(
      () => Schedule(
        unit: RepeatUnit.month,
        day: 1,
        start: start,
        end: d('2026-11-30'),
      ).validate(),
      throwsArgumentError,
    );
  });

  test('頻率的文字', () {
    expect(scheduleLabel(RepeatUnit.month, 1, 5, null), '每月 5 號');
    expect(scheduleLabel(RepeatUnit.month, 3, 0, null), '每 3 個月月底');
    expect(scheduleLabel(RepeatUnit.week, 2, 1, null), '每 2 週星期一');
    expect(scheduleLabel(RepeatUnit.year, 1, 15, 3), '每年 3 月 15 號');
  });

  group('共幾期（階段 18）', () {
    Schedule loan({int? total, int paid = 0}) => Schedule(
      unit: RepeatUnit.month,
      day: 5,
      start: d('2026-12-01'),
      totalCount: total,
      paidBefore: paid,
    );

    test('第 n 次：第 1 次是開始日期之後最近的一次', () {
      expect(toDateKey(nthOccurrence(loan(), 1)), '2026-12-05');
      expect(toDateKey(nthOccurrence(loan(), 3)), '2027-02-05');
    });

    test('共 60 期、已繳 24 期：結束日期是從開始日期起的第 36 次', () {
      final s = loan(total: 60, paid: 24).resolved();
      expect(toDateKey(s.end!), '2029-11-05');
      expect(occurrencesBetween(s, s.start, d('2040-01-01')), hasLength(36));
    });

    test('每 2 週、共 3 期', () {
      final s = Schedule(
        unit: RepeatUnit.week,
        interval: 2,
        day: 1,
        start: d('2026-12-16'),
        totalCount: 3,
      ).resolved();
      expect(keys(occurrencesBetween(s, s.start, d('2027-12-31'))), [
        '2026-12-21',
        '2027-01-04',
        '2027-01-18',
      ]);
    });

    test('期數不合理時報錯', () {
      expect(() => loan(total: 0).validate(), throwsArgumentError);
      expect(() => loan(total: 1000).validate(), throwsArgumentError);
      expect(() => loan(total: 12, paid: 12).validate(), throwsArgumentError);
      expect(() => loan(total: 12, paid: -1).validate(), throwsArgumentError);
      expect(() => loan(paid: 3).validate(), throwsArgumentError);
      expect(loan(total: 12, paid: 11).validate, returnsNormally);
    });

    test('沒有設共幾期：resolved 不改結束日期', () {
      final s = Schedule(
        unit: RepeatUnit.month,
        day: 5,
        start: d('2026-12-01'),
        end: d('2027-03-01'),
      );
      expect(s.resolved().end, d('2027-03-01'));
    });
  });
}
