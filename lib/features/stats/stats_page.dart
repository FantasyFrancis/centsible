import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/category_icons.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../budget/budget_card.dart';
import '../common/adaptive.dart';
import '../common/month_switcher.dart';
import '../records/amount_text.dart';
import 'chart_axis.dart';
import 'stats_data.dart';
import 'report_tab.dart';
import 'stats_widgets.dart';
import 'trends_tab.dart';

/// 統計頁，分成三個分頁：
/// - 本月：支出／收入的分類圓餅圖和每日趨勢（階段 6，內容不變）
/// - 趨勢：收支趨勢、分類比較、單一分類的趨勢、淨資產走勢（階段 12）
/// - 報表：某一年、近 12 個月或自訂期間的收支與分類排行（階段 12）
///
/// 「本月」的月份和明細頁共用（selectedMonthProvider），資料也是同一份
/// （monthEntriesProvider），所以兩頁看到的數字一定一致。
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage>
    with SingleTickerProviderStateMixin {
  TransactionType _type = TransactionType.expense;
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// 從趨勢圖或報表跳到「本月」看某個月。
  void _showMonth(DateTime month) {
    ref.read(selectedMonthProvider.notifier).select(month);
    _tabs.animateTo(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('統計'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '本月'),
            Tab(text: '趨勢'),
            Tab(text: '報表'),
          ],
        ),
      ),
      // 不能左右滑動切換分頁：圖表本身可以左右捲動、點選，滑動會互相搶。
      body: TabBarView(
        controller: _tabs,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _monthTab(),
          TrendsTab(onShowMonth: _showMonth),
          ReportTab(onShowMonth: _showMonth),
        ],
      ),
    );
  }

  Widget _monthTab() {
    final month = ref.watch(selectedMonthProvider);
    final entriesAsync = ref.watch(monthEntriesProvider);
    return Column(
      children: [
        MonthSwitcher(month: month),
        Expanded(
          child: entriesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(child: Text('讀取失敗：$error')),
            data: (entries) => ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                BudgetCard(entries: entries, month: month),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: SegmentedButton<TransactionType>(
                    segments: const [
                      ButtonSegment(
                        value: TransactionType.expense,
                        label: Text('支出'),
                      ),
                      ButtonSegment(
                        value: TransactionType.income,
                        label: Text('收入'),
                      ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (s) => setState(() => _type = s.first),
                  ),
                ),
                // key 帶上類型和月份：切換時建立新的元件，裡面「點到哪一塊」的狀態
                // 跟著重設，不會留著上個月第 3 塊的選取。
                _CategorySection(
                  key: ValueKey('category-$_type-$month'),
                  entries: entries,
                  type: _type,
                ),
                const Divider(height: 32),
                _DailySection(
                  key: ValueKey('daily-$_type-$month'),
                  entries: entries,
                  type: _type,
                  month: month,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 分類圓餅圖 ─────────────────────────

class _CategorySection extends StatefulWidget {
  const _CategorySection({
    super.key,
    required this.entries,
    required this.type,
  });

  final List<TransactionDetails> entries;
  final TransactionType type;

  @override
  State<_CategorySection> createState() => _CategorySectionState();
}

class _CategorySectionState extends State<_CategorySection> {
  /// 點到的分類在 slices 裡的位置；null 表示沒有選取。
  int? _selected;

  void _toggle(int index) =>
      setState(() => _selected = _selected == index ? null : index);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slices = categoryBreakdown(widget.entries, widget.type);
    final label = typeLabel(widget.type);

    if (slices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: Text(
            '這個月沒有$label紀錄',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      );
    }

    final total = slices.fold(0, (sum, s) => sum + s.amount);
    final selected = _selected == null ? null : slices[_selected!];
    // 中間的文字：沒選取時顯示總額，選取時顯示那個分類。
    final centerTitle = selected?.category.name ?? '$label合計';
    final centerAmount = selected?.amount ?? total;

    // 圖是畫在畫布上的，螢幕閱讀器讀不到，所以另外提供文字說明。
    final summary = [
      '$label分類圓餅圖，合計 ${formatMoney(total)} 元',
      for (final s in slices) '${s.category.name} ${percentText(s.ratio)}',
    ].join('，');

    // 大螢幕：圓餅圖在左、分類排行在右，不用往下捲就看得到全部（階段 17）。
    return TwoColumns(
      first: Semantics(
        container: true,
        label: summary,
        excludeSemantics: true,
        child: SizedBox(
          height: 240,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                key: const Key('category-pie'),
                PieChartData(
                  startDegreeOffset: -90, // 從 12 點鐘方向開始，順時針
                  centerSpaceRadius: 60,
                  sectionsSpace: 1, // 扇形之間留一點縫，顏色相近時也分得開
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      // 只在「放開手指」時處理，拖動、懸停都不算。
                      if (event is! FlTapUpEvent) return;
                      final index =
                          response?.touchedSection?.touchedSectionIndex ?? -1;
                      // 點到中間的空白或圖外面：取消選取。
                      if (index < 0) {
                        setState(() => _selected = null);
                      } else {
                        _toggle(index);
                      }
                    },
                  ),
                  sections: [
                    for (var i = 0; i < slices.length; i++)
                      _section(slices[i], isSelected: i == _selected),
                  ],
                ),
              ),
              // 中間的總額。IgnorePointer：不要擋住點擊，讓點擊穿透到圓餅圖。
              IgnorePointer(
                child: SizedBox(
                  width: 100,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        centerTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatMoneyWithSign(centerAmount),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      divider: const SizedBox(height: 8),
      second: Column(
        children: [
          for (var i = 0; i < slices.length; i++) ...[
            CategoryLegendTile(
              slice: slices[i],
              type: widget.type,
              isSelected: i == _selected,
              onTap: () => _toggle(i),
            ),
            // 選到的分類展開子分類明細（有用到子分類時才顯示）。
            if (i == _selected)
              SubcategoryBreakdown(
                slices: subcategoryBreakdown(
                  widget.entries,
                  widget.type,
                  slices[i].category.id,
                ),
                category: slices[i].category,
                type: widget.type,
              ),
          ],
        ],
      ),
    );
  }

  PieChartSectionData _section(
    CategorySlice slice, {
    required bool isSelected,
  }) {
    return PieChartSectionData(
      value: slice.amount.toDouble(),
      color: categoryColor(context, slice.category.color),
      // 選到的那塊往外凸出一點。
      radius: isSelected ? 56 : 48,
      // 太小的扇形放不下文字，8% 以上才顯示百分比。
      showTitle: slice.ratio >= 0.08,
      title: percentText(slice.ratio, digits: 0),
      titleStyle: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
    );
  }
}

// ───────────────────────── 每日趨勢 ─────────────────────────

class _DailySection extends ConsumerStatefulWidget {
  const _DailySection({
    super.key,
    required this.entries,
    required this.type,
    required this.month,
  });

  final List<TransactionDetails> entries;
  final TransactionType type;
  final DateTime month;

  @override
  ConsumerState<_DailySection> createState() => _DailySectionState();
}

class _DailySectionState extends ConsumerState<_DailySection> {
  /// 點到的那天在 daily 裡的位置（0 = 1 號）。
  int? _selectedDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final daily = dailyTotals(widget.entries, widget.type, widget.month);
    final average = dailyAverage(daily, widget.month, today);
    final label = typeLabel(widget.type);
    final barColor = widget.type == TransactionType.expense
        ? AmountColors.expenseOf(context)
        : AmountColors.incomeOf(context);
    final maxValue = daily.fold(0, (a, b) => a > b ? a : b);
    final maxDay = daily.indexOf(maxValue); // 第一個最高的日子
    final scale = niceScale(0, maxValue);
    final bottomReserved = bottomTitleHeight(context, lines: 1);
    String dayText(int index) => DateFormat(
      'M月d日',
      'zh_TW',
    ).format(DateTime(widget.month.year, widget.month.month, index + 1));

    final summary = maxValue == 0
        ? '每日$label長條圖，這個月沒有$label'
        : '每日$label長條圖，最高是 ${dayText(maxDay)} ${formatMoney(maxValue)} 元，'
              '日平均 ${formatMoney(average)} 元';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('每日$label', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '日平均 ${formatMoneyWithSign(average)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Semantics(
            // container：自成一個獨立的項目，不要和上面的標題文字合併在一起念。
            container: true,
            label: summary,
            excludeSemantics: true,
            child: ChartWithAxis(
              scale: scale,
              height: 160 + bottomReserved,
              bottomReserved: bottomReserved,
              count: daily.length,
              perItem: 0, // 一個月的天數一定放得下，不用捲動
              widenWithText: false,
              chart: BarChart(
                key: const Key('daily-bars'),
                BarChartData(
                  maxY: scale.max,
                  minY: 0,
                  barTouchData: BarTouchData(
                    // 點到的那天：長條上方浮出日期和金額；圖下方的文字也會跟著換
                    // （螢幕閱讀器讀得到、測試也找得到）。
                    handleBuiltInTouches: false,
                    touchExtraThreshold: columnTouch(3),
                    touchCallback: (event, response) {
                      if (event is! FlTapUpEvent) return;
                      final index = response?.spot?.touchedBarGroupIndex;
                      setState(
                        () =>
                            _selectedDay = index == _selectedDay ? null : index,
                      );
                    },
                    touchTooltipData: barTooltip(
                      theme,
                      item: (group, _) => BarTooltipItem(
                        '${dayText(group.x - 1)}\n'
                        '${formatMoneyWithSign(daily[group.x - 1])}',
                        tooltipTextStyle(theme),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < daily.length; i++)
                      BarChartGroupData(
                        x: i + 1,
                        showingTooltipIndicators: i == _selectedDay ? [0] : [],
                        barRods: [
                          BarChartRodData(
                            toY: daily[i].toDouble(),
                            width: 6,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(2),
                            ),
                            // 選到的那天用實色，其他淡一點。沒選時全部實色。
                            color: _selectedDay == null || _selectedDay == i
                                ? barColor
                                : barColor.withValues(alpha: 0.35),
                          ),
                        ],
                      ),
                  ],
                  // 日平均的虛線
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      if (average > 0)
                        HorizontalLine(
                          y: average.toDouble(),
                          color: theme.colorScheme.outline,
                          strokeWidth: 1,
                          dashArray: [4, 4],
                        ),
                    ],
                  ),
                  gridData: scale.grid(theme),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: noAxisTitles,
                    rightTitles: noAxisTitles,
                    leftTitles: noAxisTitles,
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: bottomReserved,
                        getTitlesWidget: (value, meta) {
                          final day = value.toInt();
                          // 31 天全部標會擠在一起，只標 1、5、10、15、20、25 和最後一天。
                          final show =
                              day == 1 ||
                              day % 5 == 0 && day <= daily.length - 3 ||
                              day == daily.length;
                          if (!show) return const SizedBox.shrink();
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              '$day',
                              style: theme.textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // 點到某一天時顯示那天的金額；否則顯示最高的一天。
          Text(
            _selectedDay != null
                ? '${dayText(_selectedDay!)} $label ${formatMoneyWithSign(daily[_selectedDay!])}'
                : maxValue == 0
                ? '這個月沒有$label'
                : '最高：${dayText(maxDay)} ${formatMoneyWithSign(maxValue)}',
            key: const Key('daily-caption'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
