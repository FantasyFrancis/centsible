import 'package:centsible/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // ProviderContainer：不需要畫面，直接測試 provider 的邏輯。
  ProviderContainer containerWithToday(DateTime today) {
    final container = ProviderContainer(
      overrides: [todayProvider.overrideWithValue(today)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('預設是今天所在的月份', () {
    final container = containerWithToday(DateTime(2026, 12, 2));
    expect(container.read(selectedMonthProvider), DateTime(2026, 12));
  });

  test('下個月會跨年：2026 年 12 月 → 2027 年 1 月', () {
    final container = containerWithToday(DateTime(2026, 12, 2));
    container.read(selectedMonthProvider.notifier).next();
    expect(container.read(selectedMonthProvider), DateTime(2027, 1));
  });

  test('上個月會跨年：2026 年 1 月 → 2025 年 12 月', () {
    final container = containerWithToday(DateTime(2026, 1, 31));
    container.read(selectedMonthProvider.notifier).previous();
    expect(container.read(selectedMonthProvider), DateTime(2025, 12));
  });

  test('reset 回到本月', () {
    final container = containerWithToday(DateTime(2026, 12, 2));
    final notifier = container.read(selectedMonthProvider.notifier);
    notifier.previous();
    notifier.previous();
    notifier.reset();
    expect(container.read(selectedMonthProvider), DateTime(2026, 12));
  });

  group('月曆選到的日子', () {
    test('本月預設是今天；其他月份預設是 1 號', () {
      final container = containerWithToday(DateTime(2026, 12, 2));
      expect(container.read(selectedDayProvider), DateTime(2026, 12, 2));
      container.read(selectedMonthProvider.notifier).previous();
      expect(container.read(selectedDayProvider), DateTime(2026, 11, 1));
    });

    test('換月份時，選到的日子跟著重設', () {
      final container = containerWithToday(DateTime(2026, 12, 2));
      container
          .read(selectedDayProvider.notifier)
          .select(DateTime(2026, 12, 25));
      expect(container.read(selectedDayProvider), DateTime(2026, 12, 25));
      container.read(selectedMonthProvider.notifier).next();
      expect(container.read(selectedDayProvider), DateTime(2027, 1, 1));
      // 回到本月也是預設的今天，不是之前選的 25 號。
      container.read(selectedMonthProvider.notifier).reset();
      expect(container.read(selectedDayProvider), DateTime(2026, 12, 2));
    });

    test('select 只保留年月日', () {
      final container = containerWithToday(DateTime(2026, 12, 2));
      container
          .read(selectedDayProvider.notifier)
          .select(DateTime(2026, 12, 9, 18, 30));
      expect(container.read(selectedDayProvider), DateTime(2026, 12, 9));
    });
  });

  test('列表／月曆切換', () {
    final container = containerWithToday(DateTime(2026, 12, 2));
    expect(container.read(recordsViewProvider), RecordsView.list);
    container.read(recordsViewProvider.notifier).toggle();
    expect(container.read(recordsViewProvider), RecordsView.calendar);
    container.read(recordsViewProvider.notifier).toggle();
    expect(container.read(recordsViewProvider), RecordsView.list);
  });
}
