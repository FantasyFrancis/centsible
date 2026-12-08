import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/local_date.dart';
import '../../providers.dart';
import 'stats_period.dart';

/// 選期間：近 12 個月、某一年、全部、自訂（可以選到某一天）。
/// 趨勢和報表分頁共用同一個期間（statsPeriodProvider）。
class PeriodPicker extends ConsumerWidget {
  const PeriodPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(statsPeriodProvider);
    final today = ref.watch(todayProvider);
    final entries = ref.watch(allEntriesProvider).value ?? const [];
    final notifier = ref.read(statsPeriodProvider.notifier);
    final firstDate = entries.isEmpty
        ? today
        : parseDateKey(entries.first.entry.occurredOn);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap：字體放大、螢幕很窄時自動換行。
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                key: const Key('period-last12'),
                label: const Text('近 12 個月'),
                selected: period.kind == PeriodKind.last12,
                onSelected: (_) => notifier.set(StatsPeriod.last12(today)),
              ),
              ChoiceChip(
                key: const Key('period-year'),
                label: Text(
                  period.kind == PeriodKind.year
                      ? '${period.start.year} 年'
                      : '某一年',
                ),
                selected: period.kind == PeriodKind.year,
                onSelected: (_) async {
                  final year = await _pickYear(
                    context,
                    from: firstDate.year,
                    to: today.year,
                    selected: period.kind == PeriodKind.year
                        ? period.start.year
                        : null,
                  );
                  if (year != null) notifier.set(StatsPeriod.year(year));
                },
              ),
              ChoiceChip(
                key: const Key('period-all'),
                label: const Text('全部'),
                selected: period.kind == PeriodKind.all,
                onSelected: (_) =>
                    notifier.set(StatsPeriod.all(firstDate, today)),
              ),
              ChoiceChip(
                key: const Key('period-custom'),
                label: const Text('自訂'),
                selected: period.kind == PeriodKind.custom,
                onSelected: (_) async {
                  final range = await _pickRange(context, period, today);
                  if (range != null) {
                    notifier.set(StatsPeriod.custom(range.start, range.end));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            period.rangeText,
            key: const Key('period-range'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }

  Future<int?> _pickYear(
    BuildContext context, {
    required int from,
    required int to,
    int? selected,
  }) {
    return showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('選擇年份'),
        children: [
          for (var year = to; year >= from; year--)
            SimpleDialogOption(
              key: ValueKey('year-$year'),
              onPressed: () => Navigator.of(context).pop(year),
              child: Text(
                '$year 年',
                style: year == selected
                    ? TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }

  Future<DateTimeRange?> _pickRange(
    BuildContext context,
    StatsPeriod period,
    DateTime today,
  ) {
    final first = DateTime(2000);
    final last = DateTime(today.year + 1, 12, 31);
    DateTime clamp(DateTime d) => d.isBefore(first)
        ? first
        : d.isAfter(last)
        ? last
        : d;
    return showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      currentDate: today,
      initialDateRange: DateTimeRange(
        start: clamp(period.start),
        end: clamp(period.end),
      ),
      helpText: '選擇期間',
      saveText: '確定',
    );
  }
}
