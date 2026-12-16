import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/recurring/schedule.dart';
import '../../data/tables.dart';

/// 固定收支怎麼結束。
enum EndMode {
  /// 不結束。
  none,

  /// 到某一天為止。
  date,

  /// 共幾期（例如車貸 60 期）。
  count,
}

/// 表單上正在編輯的頻率與期間。
class ScheduleDraft {
  const ScheduleDraft({
    this.unit = RepeatUnit.month,
    this.interval = 1,
    required this.day,
    this.month,
    required this.start,
    this.end,
    EndMode? endMode,
    this.totalCount,
    this.paidBefore = 0,
    this.confirmFirst = false,
    this.backfill = false,
  }) : endMode = endMode ?? (end == null ? EndMode.none : EndMode.date);

  final RepeatUnit unit;
  final int interval;
  final int day;
  final int? month;
  final DateTime start;

  /// 「到某一天」的日期。切換成其他結束方式時保留，切回來不用重選。
  final DateTime? end;
  final EndMode endMode;

  /// 「共幾期」的總期數；輸入框是空的或不是數字時是 null。
  final int? totalCount;

  /// 「共幾期」裡已經在 App 以外繳了幾期。
  final int paidBefore;
  final bool confirmFirst;

  /// 新增時，開始日期在過去：要不要補上開始日期到今天的紀錄。
  final bool backfill;

  /// 儲存用的設定。「共幾期」的結束日期換算成最後一期的日期。
  Schedule toSchedule() => Schedule(
    unit: unit,
    interval: interval,
    day: day,
    month: month,
    start: start,
    end: endMode == EndMode.date ? end : null,
    totalCount: endMode == EndMode.count ? totalCount : null,
    paidBefore: endMode == EndMode.count ? paidBefore : 0,
  ).resolved();

  ScheduleDraft copyWith({
    RepeatUnit? unit,
    int? interval,
    int? day,
    int? month,
    DateTime? start,
    DateTime? end,
    bool clearEnd = false,
    EndMode? endMode,
    int? totalCount,
    bool clearTotalCount = false,
    int? paidBefore,
    bool? confirmFirst,
    bool? backfill,
  }) => ScheduleDraft(
    unit: unit ?? this.unit,
    interval: interval ?? this.interval,
    day: day ?? this.day,
    month: month ?? this.month,
    start: start ?? this.start,
    end: clearEnd ? null : end ?? this.end,
    endMode: endMode ?? this.endMode,
    totalCount: clearTotalCount ? null : totalCount ?? this.totalCount,
    paidBefore: paidBefore ?? this.paidBefore,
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
            // 結束日期不能早於開始日期：跟著移到開始日期。
            if (next.end != null && next.end!.isBefore(picked)) {
              next = next.copyWith(end: picked);
            }
            onChanged(next);
          },
        ),
        const SizedBox(height: 4),
        Text('結束', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<EndMode>(
          key: const Key('end-mode'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: EndMode.none, label: Text('不結束')),
            ButtonSegment(value: EndMode.date, label: Text('到某一天')),
            ButtonSegment(value: EndMode.count, label: Text('共幾期')),
          ],
          selected: {draft.endMode},
          onSelectionChanged: (s) {
            var next = draft.copyWith(endMode: s.first);
            // 第一次選「到某一天」：先放開始日期一年後，再讓使用者改。
            if (s.first == EndMode.date && next.end == null) {
              next = next.copyWith(
                end: DateTime(
                  draft.start.year + 1,
                  draft.start.month,
                  draft.start.day,
                ),
              );
            }
            onChanged(next);
          },
        ),
        if (draft.endMode == EndMode.date)
          ListTile(
            key: const Key('end-date'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_busy_outlined),
            title: const Text('結束日期'),
            subtitle: Text(
              draft.end == null ? '請選擇' : dateText.format(draft.end!),
            ),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate:
                    draft.end != null && !draft.end!.isBefore(draft.start)
                    ? draft.end!
                    : draft.start,
                firstDate: draft.start,
                lastDate: DateTime(2100),
              );
              if (picked != null) onChanged(draft.copyWith(end: picked));
            },
          ),
        if (draft.endMode == EndMode.count) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  key: const Key('total-count'),
                  initialValue: draft.totalCount?.toString() ?? '',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: '共幾期',
                    border: OutlineInputBorder(),
                  ),
                  validator: (_) => _countError(draft),
                  onChanged: (text) {
                    final n = int.tryParse(text);
                    onChanged(
                      n == null
                          ? draft.copyWith(clearTotalCount: true)
                          : draft.copyWith(totalCount: n),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  key: const Key('paid-before'),
                  initialValue: draft.paidBefore == 0
                      ? ''
                      : draft.paidBefore.toString(),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: '已經繳了幾期',
                    hintText: '0',
                    border: OutlineInputBorder(),
                  ),
                  validator: (_) => _paidError(draft),
                  onChanged: (text) => onChanged(
                    draft.copyWith(paidBefore: int.tryParse(text) ?? 0),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _countHint(draft, schedule, dateText),
            key: const Key('count-hint'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
        ],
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

  static String? _countError(ScheduleDraft d) {
    final n = d.totalCount;
    if (n == null) return '請輸入期數';
    if (n < 1 || n > Schedule.maxCount) return '1 到 ${Schedule.maxCount} 期';
    return null;
  }

  static String? _paidError(ScheduleDraft d) {
    final n = d.totalCount;
    if (n != null && d.paidBefore >= n) return '要少於總期數';
    return null;
  }

  /// 「共幾期」下面的說明：App 會記幾期、最後一期是哪天。
  static String _countHint(
    ScheduleDraft d,
    Schedule schedule,
    DateFormat dateText,
  ) {
    if (_countError(d) != null || _paidError(d) != null) {
      return '在 App 以外已經繳過的期數不會補記；開始日期請選下一期的日期';
    }
    final left = d.totalCount! - d.paidBefore;
    final last = schedule.end == null
        ? ''
        : '，最後一期是 ${dateText.format(schedule.end!)}';
    return d.paidBefore == 0
        ? '從開始日期起記 $left 期$last'
        : '已繳 ${d.paidBefore} 期不補記，從開始日期起再記 $left 期$last';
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
