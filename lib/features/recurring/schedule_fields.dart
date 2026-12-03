import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/recurring/schedule.dart';
import '../../data/tables.dart';

/// 表單上正在編輯的頻率與期間。
class ScheduleDraft {
  const ScheduleDraft({
    this.unit = RepeatUnit.month,
    this.interval = 1,
    required this.day,
    this.month,
    required this.start,
    this.end,
    this.confirmFirst = false,
    this.backfill = false,
  });

  final RepeatUnit unit;
  final int interval;
  final int day;
  final int? month;
  final DateTime start;
  final DateTime? end;
  final bool confirmFirst;

  /// 新增時，開始日期在過去：要不要補上開始日期到今天的紀錄。
  final bool backfill;

  Schedule toSchedule() => Schedule(
    unit: unit,
    interval: interval,
    day: day,
    month: month,
    start: start,
    end: end,
  );

  ScheduleDraft copyWith({
    RepeatUnit? unit,
    int? interval,
    int? day,
    int? month,
    DateTime? start,
    DateTime? end,
    bool clearEnd = false,
    bool? confirmFirst,
    bool? backfill,
  }) => ScheduleDraft(
    unit: unit ?? this.unit,
    interval: interval ?? this.interval,
    day: day ?? this.day,
    month: month ?? this.month,
    start: start ?? this.start,
    end: clearEnd ? null : end ?? this.end,
    confirmFirst: confirmFirst ?? this.confirmFirst,
    backfill: backfill ?? this.backfill,
  );

  /// 換頻率單位時，日期改成開始日期對應的值（例如換成每週，就用開始日期是星期幾）。
  ScheduleDraft withUnit(RepeatUnit newUnit) => switch (newUnit) {
    RepeatUnit.month => copyWith(unit: newUnit, day: start.day),
    RepeatUnit.week => copyWith(unit: newUnit, day: start.weekday),
    RepeatUnit.year => copyWith(
      unit: newUnit,
      month: start.month,
      day: start.day,
    ),
  };
}

const _weekdayNames = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

/// 固定收支表單的「頻率、期間、確認方式」區塊。
class ScheduleFields extends StatelessWidget {
  const ScheduleFields({
    super.key,
    required this.draft,
    required this.today,
    required this.isNew,
    required this.onChanged,
  });

  final ScheduleDraft draft;
  final DateTime today;
  final bool isNew;
  final ValueChanged<ScheduleDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unitWord = switch (draft.unit) {
      RepeatUnit.month => '個月',
      RepeatUnit.week => '週',
      RepeatUnit.year => '年',
    };
    final schedule = draft.toSchedule();
    final past = draft.start.isBefore(today)
        ? occurrencesBetween(
            schedule,
            draft.start,
            DateTime(today.year, today.month, today.day),
          ).length
        : 0;
    final from = isNew && draft.backfill
        ? draft.start
        : (draft.start.isAfter(today) ? draft.start : today);
    final upcoming = <DateTime>[];
    for (
      var d = occurrenceOnOrAfter(schedule, from);
      d != null && upcoming.length < 3;
      d = occurrenceAfter(schedule, d)
    ) {
      upcoming.add(d);
    }
    final dateText = DateFormat('yyyy年M月d日', 'zh_TW');
    final shortDate = DateFormat('M月d日', 'zh_TW');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('頻率', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        DropdownButtonFormField<RepeatUnit>(
          key: const Key('repeat-unit'),
          initialValue: draft.unit,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: '單位',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: RepeatUnit.month, child: Text('每月')),
            DropdownMenuItem(value: RepeatUnit.week, child: Text('每週')),
            DropdownMenuItem(value: RepeatUnit.year, child: Text('每年')),
          ],
          onChanged: (u) => onChanged(draft.withUnit(u!)),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          // key 帶上單位：換單位時重建，選項文字（個月／週／年）才會更新。
          key: ValueKey('repeat-interval-${draft.unit.name}'),
          initialValue: draft.interval,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: '間隔',
            border: OutlineInputBorder(),
          ),
          items: [
            for (var i = 1; i <= 12; i++)
              DropdownMenuItem(
                value: i,
                child: Text(i == 1 ? '每$unitWord' : '每 $i $unitWord'),
              ),
          ],
          onChanged: (i) => onChanged(draft.copyWith(interval: i)),
        ),
        const SizedBox(height: 12),
        ..._dayFields(),
        const SizedBox(height: 4),
        ListTile(
          key: const Key('start-date'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Text('開始日期'),
          subtitle: Text(dateText.format(draft.start)),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: draft.start,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (picked == null) return;
            var next = draft.copyWith(start: picked);
            if (next.end != null && next.end!.isBefore(picked)) {
              next = next.copyWith(clearEnd: true);
            }
            onChanged(next);
          },
        ),
        ListTile(
          key: const Key('end-date'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_busy_outlined),
          title: const Text('結束日期'),
          subtitle: Text(
            draft.end == null
                ? '不結束（例如車貸可以設最後一期）'
                : dateText.format(draft.end!),
          ),
          trailing: draft.end == null
              ? null
              : IconButton(
                  tooltip: '清除結束日期',
                  icon: const Icon(Icons.clear),
                  onPressed: () => onChanged(draft.copyWith(clearEnd: true)),
                ),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: draft.end ?? draft.start,
              firstDate: draft.start,
              lastDate: DateTime(2100),
            );
            if (picked != null) onChanged(draft.copyWith(end: picked));
          },
        ),
        SwitchListTile(
          key: const Key('confirm-first'),
          contentPadding: EdgeInsets.zero,
          title: const Text('到期時先讓我確認金額'),
          subtitle: const Text('適合每期金額不同的帳單，例如電費。關掉的話，到期會自動記入'),
          value: draft.confirmFirst,
          onChanged: (v) => onChanged(draft.copyWith(confirmFirst: v)),
        ),
        if (isNew && past > 0)
          CheckboxListTile(
            key: const Key('backfill'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('補上開始日期到今天的 $past 筆'),
            subtitle: const Text('已經手動記過或匯入過的話，不要勾，以免重複'),
            value: draft.backfill,
            onChanged: (v) => onChanged(draft.copyWith(backfill: v ?? false)),
          ),
        const SizedBox(height: 4),
        Text(
          upcoming.isEmpty
              ? '這段期間沒有任何一次，請檢查開始和結束日期'
              : '接下來：${upcoming.map(shortDate.format).join('、')}',
          key: const Key('upcoming'),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  List<Widget> _dayFields() {
    switch (draft.unit) {
      case RepeatUnit.month:
        return [
          DropdownButtonFormField<int>(
            key: const Key('repeat-day'),
            initialValue: draft.day,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: '日期',
              border: const OutlineInputBorder(),
              helperText: draft.day >= 29 ? '沒有這一天的月份，記在那個月的最後一天' : null,
              helperMaxLines: 2,
            ),
            items: [
              for (var d = 1; d <= 31; d++)
                DropdownMenuItem(value: d, child: Text('$d 號')),
              const DropdownMenuItem(value: 0, child: Text('月底')),
            ],
            onChanged: (d) => onChanged(draft.copyWith(day: d)),
          ),
        ];
      case RepeatUnit.week:
        return [
          DropdownButtonFormField<int>(
            key: const Key('repeat-weekday'),
            initialValue: draft.day,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '星期幾',
              border: OutlineInputBorder(),
            ),
            items: [
              for (var d = 1; d <= 7; d++)
                DropdownMenuItem(value: d, child: Text(_weekdayNames[d - 1])),
            ],
            onChanged: (d) => onChanged(draft.copyWith(day: d)),
          ),
        ];
      case RepeatUnit.year:
        return [
          DropdownButtonFormField<int>(
            key: const Key('repeat-month'),
            initialValue: draft.month,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '月份',
              border: OutlineInputBorder(),
            ),
            items: [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text('$m 月')),
            ],
            onChanged: (m) => onChanged(draft.copyWith(month: m)),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: const Key('repeat-day'),
            initialValue: draft.day.clamp(1, 31),
            isExpanded: true,
            decoration: InputDecoration(
              labelText: '日期',
              border: const OutlineInputBorder(),
              helperText: draft.month == 2 && draft.day == 29
                  ? '平年記在 2 月 28 日'
                  : null,
            ),
            items: [
              for (var d = 1; d <= 31; d++)
                DropdownMenuItem(value: d, child: Text('$d 號')),
            ],
            onChanged: (d) => onChanged(draft.copyWith(day: d)),
          ),
        ];
    }
  }
}
