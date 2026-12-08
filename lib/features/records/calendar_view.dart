import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/local_date.dart';
import '../../core/money.dart';
import '../../data/daos/transactions_dao.dart';
import '../../providers.dart';
import 'amount_text.dart';
import 'records_page.dart' show openTransactionForm;
import 'records_summary.dart';
import 'records_widgets.dart';

/// 月曆檢視：月摘要、月曆格子、選到那一天的紀錄。
class CalendarView extends ConsumerWidget {
  const CalendarView({super.key, required this.entries});

  /// 這個月的所有紀錄（由明細頁傳進來，和列表檢視用同一份資料）。
  final List<TransactionDetails> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedMonthProvider);
    final selectedDay = ref.watch(selectedDayProvider);
    // 每天的紀錄，用 YYYY-MM-DD 查詢。格子要顯示金額，下方要列出選到那天的紀錄。
    final byDay = {for (final g in groupByDay(entries)) g.dateKey: g};
    final selectedGroup = byDay[toDateKey(selectedDay)];

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: MonthSummaryCard(totals: Totals.of(entries))),
        SliverToBoxAdapter(
          child: _SwipeToChangeMonth(
            child: _CalendarGrid(month: month, byDay: byDay),
          ),
        ),
        const SliverToBoxAdapter(child: Divider(height: 1)),
        SliverToBoxAdapter(
          child: selectedGroup == null
              ? _EmptyDay(day: selectedDay)
              : DaySection(group: selectedGroup),
        ),
        // 留空間給右下角的新增按鈕。
        const SliverToBoxAdapter(child: SizedBox(height: 88)),
      ],
    );
  }
}

/// 左右滑動換月份：往左滑看下個月，往右滑看上個月（和翻月曆的方向一樣）。
class _SwipeToChangeMonth extends ConsumerWidget {
  const _SwipeToChangeMonth({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      // 只處理水平拖動；上下拖動仍然交給外面的 CustomScrollView 捲動。
      onHorizontalDragEnd: (details) {
        // 用放開時的速度判斷，不用距離：輕輕一撥就能換頁，
        // 慢慢拖一點點又放開則不算（避免點日期時手指稍微滑到就換月份）。
        final velocity = details.primaryVelocity ?? 0;
        final notifier = ref.read(selectedMonthProvider.notifier);
        if (velocity < -300) notifier.next();
        if (velocity > 300) notifier.previous();
      },
      child: child,
    );
  }
}

class _CalendarGrid extends ConsumerWidget {
  const _CalendarGrid({required this.month, required this.byDay});

  final DateTime month;
  final Map<String, DayGroup> byDay;

  static const _weekdays = ['日', '一', '二', '三', '四', '五', '六'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cells = calendarCells(month.year, month.month);
    final today = ref.watch(todayProvider);
    final selected = ref.watch(selectedDayProvider);

    // 格子只有手機寬度的七分之一。系統字體放大超過 1.3 倍時，格子裡的數字
    // 再大也放不下，所以這一塊最多放大到 1.3 倍；下方的紀錄列表不受限制，
    // 需要大字的使用者仍然可以在那裡看清楚金額。
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          children: [
            // 星期列
            Row(
              children: [
                for (final w in _weekdays)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        w,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            // 一週一列。cells 的長度一定是 7 的倍數（見 calendarCells）。
            for (var week = 0; week < cells.length ~/ 7; week++)
              Row(
                children: [
                  for (final day in cells.skip(week * 7).take(7))
                    Expanded(
                      child: day == null
                          ? const SizedBox(height: _DayCell.height)
                          : _DayCell(
                              day: day,
                              totals: byDay[toDateKey(day)]?.totals,
                              isToday: DateUtils.isSameDay(day, today),
                              isSelected: DateUtils.isSameDay(day, selected),
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends ConsumerWidget {
  const _DayCell({
    required this.day,
    required this.totals,
    required this.isToday,
    required this.isSelected,
  });

  static const height = 60.0;

  final DateTime day;

  /// 這天的收支；沒有紀錄是 null。
  final Totals? totals;
  final bool isToday;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final income = totals?.income ?? 0;
    final expense = totals?.expense ?? 0;
    final small = theme.textTheme.labelSmall?.copyWith(
      fontSize: 10,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    // 螢幕閱讀器念的內容：格子裡的「12」「120」對看不到畫面的人沒有意義。
    final label = [
      DateFormat('M月d日 EEEE', 'zh_TW').format(day),
      if (isToday) '今天',
      if (income > 0) '收入 ${formatMoney(income)} 元',
      if (expense > 0) '支出 ${formatMoney(expense)} 元',
    ].join('，');
    void select() => ref.read(selectedDayProvider.notifier).select(day);

    return Semantics(
      key: ValueKey('day-${toDateKey(day)}'),
      label: label,
      button: true,
      selected: isSelected,
      // 子元件的文字（數字）不要再念一次。
      // 注意：excludeSemantics 會連 InkWell 的「點擊」也一起排除，
      // 所以點擊要在這裡另外提供，否則螢幕閱讀器的使用者選不了日子。
      excludeSemantics: true,
      onTap: select,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: select,
        child: Container(
          height: height,
          margin: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            color: isSelected ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          // scaleDown：內容放得下就原尺寸，放不下（例如同一天有收入也有支出、
          // 字體又放大）就整體縮小，不會超出格子。
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 今天：日期數字放在實心圓裡，一眼就找得到。
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: isToday
                      ? BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        )
                      : null,
                  child: Text(
                    '${day.day}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isToday ? scheme.onPrimary : null,
                      fontWeight: isToday ? FontWeight.bold : null,
                    ),
                  ),
                ),
                if (income > 0)
                  Text(
                    formatCompact(income),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: small?.copyWith(
                      color: AmountColors.incomeOf(context),
                    ),
                  ),
                if (expense > 0)
                  Text(
                    formatCompact(expense),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: small?.copyWith(
                      color: AmountColors.expenseOf(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 選到的那天沒有紀錄。
class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Text(
            '${DateFormat('M月d日', 'zh_TW').format(day)}沒有紀錄',
            style: TextStyle(color: color),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: () => openTransactionForm(context, initialDate: day),
            icon: const Icon(Icons.add),
            label: const Text('在這天記一筆'),
          ),
        ],
      ),
    );
  }
}
