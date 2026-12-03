import 'package:centsible/core/local_date.dart';
import 'package:centsible/core/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'zh_TW';
    await initializeDateFormatting('zh_TW');
  });

  group('月曆格子', () {
    test('2026 年 12 月：1 號是星期二，前面空兩格，共 5 週', () {
      final cells = calendarCells(2026, 12);
      expect(cells.length, 35);
      expect(cells.take(2), [null, null]);
      expect(cells[2], DateTime(2026, 12, 1));
      expect(cells[32], DateTime(2026, 12, 31));
      expect(cells.skip(33), [null, null]);
    });

    test('2026 年 2 月：1 號剛好是星期日，28 天剛好 4 週，沒有空格', () {
      final cells = calendarCells(2026, 2);
      expect(cells.length, 28);
      expect(cells.first, DateTime(2026, 2, 1));
      expect(cells.last, DateTime(2026, 2, 28));
      expect(cells, isNot(contains(null)));
    });

    test('2026 年 8 月：1 號是星期六，需要 6 週', () {
      final cells = calendarCells(2026, 8);
      expect(cells.length, 42);
      expect(cells.indexOf(DateTime(2026, 8, 1)), 6);
      expect(cells.indexOf(DateTime(2026, 8, 31)), 36);
    });

    test('閏年 2 月有 29 天', () {
      final days = calendarCells(2028, 2).whereType<DateTime>();
      expect(days.length, 29);
    });

    test('每一格都在正確的星期欄位', () {
      for (var month = 1; month <= 12; month++) {
        final cells = calendarCells(2026, month);
        for (var i = 0; i < cells.length; i++) {
          final day = cells[i];
          if (day != null) expect(day.weekday % 7, i % 7);
        }
      }
    });
  });

  group('精簡金額', () {
    test('一萬以下照常顯示', () {
      expect(formatCompact(0), '0');
      expect(formatCompact(980), '980');
      expect(formatCompact(9999), '9,999');
    });

    test('萬、億，小數一位，整數不顯示 .0', () {
      expect(formatCompact(10000), '1萬');
      expect(formatCompact(12345), '1.2萬');
      expect(formatCompact(50000), '5萬');
      expect(formatCompact(123456789), '1.2億');
    });

    test('無條件捨去，不會誇大金額', () {
      expect(formatCompact(99999), '9.9萬');
      expect(formatCompact(19999), '1.9萬');
    });

    test('負數', () {
      expect(formatCompact(-12345), '-1.2萬');
      expect(formatCompact(-500), '-500');
    });
  });
}
