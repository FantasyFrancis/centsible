import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/money.dart';
import '../../core/memo.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../accounts/account_view_settings.dart';
import '../records/amount_text.dart';
import 'chart_axis.dart';
import 'period_picker.dart';
import 'stats_data.dart';
import 'stats_period.dart';
import 'stats_widgets.dart';
import 'trend_data.dart';

/// 統計的「趨勢」分頁：收支趨勢、分類比較、單一分類的趨勢、淨資產走勢。
class TrendsTab extends ConsumerStatefulWidget {
  const TrendsTab({super.key, required this.onShowMonth});

  /// 點「看這個月的統計」時，跳到「本月」分頁看那個月。
  final ValueChanged<DateTime> onShowMonth;

  @override
  ConsumerState<TrendsTab> createState() => TrendsTabState();
}

class TrendsTabState extends ConsumerState<TrendsTab> {
  // 收支趨勢圖上點到的那一段。
  int? _selectedBucket;

  // 分類比較和單一分類趨勢共用：支出或收入。
  TransactionType _type = TransactionType.expense;
  CompareBase _base = CompareBase.last3Average;
  DateTime? _compareMonth;
  bool _showAllChanges = false;

  int? _categoryId;
  int? _subcategoryId;
  int? _selectedCategoryBucket;

  int? _selectedNetWorth;

  /// 從分類比較點進來時，捲到單一分類的圖。
  final _categoryTrendKey = GlobalKey();

  // 每張圖的資料只在輸入改變時重算（階段 14 效能）：
  // 點長條、捲動只改了「選到哪一個」，不必把兩萬筆紀錄再掃一遍。
  final _buckets = Memo<List<PeriodBucket>>();
  final _totals = Memo<List<PeriodTotals>>();
  final _changes = Memo<List<CategoryChange>>();
  final _inPeriod = Memo<List<TransactionDetails>>();
  final _ranking = Memo<List<CategorySlice>>();
  final _usedSubs = Memo<Set<int>>();
  final _categoryValues = Memo<List<int>>();
  final _netWorth = Memo<List<NetWorthPoint?>>();

  /// 測試用：每張圖的資料實際算了幾次。
  @visibleForTesting
  Map<String, int> get computeCounts => {
    'totals': _totals.computeCount,
    'changes': _changes.computeCount,
    'categoryValues': _categoryValues.computeCount,
    'netWorth': _netWorth.computeCount,
  };

  void _resetSelections() {
    _selectedBucket = null;
    _selectedCategoryBucket = null;
    _selectedNetWorth = null;
    _compareMonth = null;
  }

  @override
  Widget build(BuildContext context) {
    // 換期間時，圖上點到的位置不再有意義，全部重設。
    ref.listen(statsPeriodProvider, (_, _) => setState(_resetSelections));
    final entriesAsync = ref.watch(allEntriesProvider);
    return entriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('讀取失敗：$error')),
      data: (entries) {
        final period = ref.watch(statsPeriodProvider);
        final today = ref.watch(todayProvider);
        final buckets = _buckets([period], () => period.buckets);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PeriodPicker(),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: Text('還沒有紀錄')),
              )
            else ...[
              _incomeExpenseSection(entries, period, buckets, today),
              const Divider(height: 32),
              _comparisonSection(entries, buckets, today),
              const Divider(height: 32),
              _categoryTrendSection(entries, period, buckets, today),
              const Divider(height: 32),
              _netWorthSection(entries, period, buckets, today),
            ],
          ],
        );
      },
    );
  }

  // ───────────────────────── 收支趨勢 ─────────────────────────

  Widget _incomeExpenseSection(
    List<TransactionDetails> entries,
    StatsPeriod period,
    List<PeriodBucket> buckets,
    DateTime today,
  ) {
    final theme = Theme.of(context);
    final totals = _totals([
      entries,
      buckets,
    ], () => bucketTotals(entries, buckets));
    final avgIdx = averageIndices(buckets, today);
    final avgIncome = averageOf([for (final t in totals) t.income], avgIdx);
    final avgExpense = averageOf([for (final t in totals) t.expense], avgIdx);
    final avgNet = avgIncome - avgExpense;
    final excludesCurrent =
        avgIdx.length < buckets.where((b) => !b.isFuture(today)).length;
    final net = theme.colorScheme.primary;

    final maxY = totals.fold(
      0,
      (m, t) => math.max(m, math.max(t.income, t.expense)),
    );
    final minNet = totals.fold(0, (m, t) => math.min(m, t.net));
    final scale = niceScale(minNet, maxY);
    final bottomReserved = bottomTitleHeight(context);
    final tipStyle = tooltipTextStyle(theme);

    final selected = _selectedBucket;
    final summary =
        '收支趨勢圖，${period.rangeText}，平均每月收入 ${formatMoney(avgIncome)} 元、'
        '支出 ${formatMoney(avgExpense)} 元、存下 ${formatMoney(avgNet)} 元';

    return _Section(
      title: '收支趨勢',
      children: [
        Wrap(
          spacing: 12,
          children: [
            _LegendDot(color: AmountColors.incomeOf(context), label: '收入'),
            _LegendDot(color: AmountColors.expenseOf(context), label: '支出'),
            _LegendDot(color: net, label: '存下'),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          label: summary,
          excludeSemantics: true,
          child: ChartWithAxis(
            scale: scale,
            count: buckets.length,
            perItem: 48,
            // 繪圖區固定 170 高，下面月份文字的高度另外加（字體放大時不會擠壓圖）。
            height: 170 + bottomReserved,
            bottomReserved: bottomReserved,
            chart: BarChart(
              key: const Key('trend-bars'),
              BarChartData(
                maxY: scale.max,
                minY: scale.min,
                barTouchData: BarTouchData(
                  handleBuiltInTouches: false,
                  touchExtraThreshold: columnTouch(8),
                  // 點到的那個月：第一根長條上方浮出那個月的三個數字。
                  touchTooltipData: barTooltip(
                    theme,
                    beside: selected == null
                        ? null
                        : (selected: selected, count: buckets.length),
                    item: (group, rod) {
                      if (rod != 0) return null;
                      final t = totals[group.x];
                      return BarTooltipItem(
                        '${buckets[group.x].label}\n'
                        '收入 ${formatMoneyWithSign(t.income)}\n'
                        '支出 ${formatMoneyWithSign(t.expense)}\n'
                        '存下 ${formatMoneyWithSign(t.net)}',
                        tipStyle,
                        textAlign: TextAlign.start,
                      );
                    },
                  ),
                  touchCallback: (event, response) {
                    if (event is! FlTapUpEvent) return;
                    final i = response?.spot?.touchedBarGroupIndex;
                    setState(
                      () => _selectedBucket = i == _selectedBucket ? null : i,
                    );
                  },
                ),
                barGroups: [
                  for (var i = 0; i < buckets.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 2,
                      showingTooltipIndicators: i == selected ? [0] : [],
                      barRods: [
                        for (final (value, color) in [
                          (totals[i].income, AmountColors.incomeOf(context)),
                          (totals[i].expense, AmountColors.expenseOf(context)),
                          (totals[i].net, net),
                        ])
                          BarChartRodData(
                            toY: value.toDouble(),
                            width: 7,
                            borderRadius: BorderRadius.zero,
                            color: color.withValues(
                              alpha: _alpha(i, selected, buckets[i], today),
                            ),
                          ),
                      ],
                    ),
                ],
                gridData: scale.grid(theme),
                borderData: FlBorderData(show: false),
                titlesData: _titles(context, buckets, bottomReserved),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (selected != null) ...[
          Text(
            '${buckets[selected].label}：收入 ${formatMoneyWithSign(totals[selected].income)}・'
            '支出 ${formatMoneyWithSign(totals[selected].expense)}・'
            '存下 ${formatMoneyWithSign(totals[selected].net)}',
            key: const Key('trend-caption'),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => widget.onShowMonth(buckets[selected].month),
              child: const Text('看這個月的分類和每日統計'),
            ),
          ),
        ] else ...[
          Text(
            '平均每月：收入 ${formatMoneyWithSign(avgIncome)}・'
            '支出 ${formatMoneyWithSign(avgExpense)}・存下 ${formatMoneyWithSign(avgNet)}',
            key: const Key('trend-caption'),
          ),
          Text(
            [
              '點長條可以看那個月',
              if (excludesCurrent) '平均不含還沒過完的月份',
              if (buckets.any((b) => b.partial || b.inProgress(today)))
                '淡色是不滿一個月',
            ].join('；'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  /// 長條的透明度：有選取時其他的淡一點；不滿一個月、還沒過完的也淡一點。
  double _alpha(int i, int? selected, PeriodBucket bucket, DateTime today) {
    // 深色背景上太淡會看不見，淡一點就好。
    if (selected != null && selected != i) {
      return Theme.of(context).brightness == Brightness.dark ? 0.4 : 0.25;
    }
    return bucket.partial || bucket.inProgress(today) ? 0.45 : 1;
  }

  // ───────────────────────── 分類比較 ─────────────────────────

  Widget _comparisonSection(
    List<TransactionDetails> entries,
    List<PeriodBucket> buckets,
    DateTime today,
  ) {
    final theme = Theme.of(context);
    final months = [
      for (final b in buckets)
        if (!b.isFuture(today)) b.month,
    ];
    if (months.isEmpty) {
      return const _Section(title: '分類比較', children: [Text('這段期間還沒開始')]);
    }
    final month = months.contains(_compareMonth) ? _compareMonth! : months.last;
    final changes = _changes([
      entries,
      _type,
      month,
      _base,
    ], () => categoryChanges(entries, _type, month, _base));
    final shown = _showAllChanges ? changes : changes.take(5).toList();
    final label = typeLabel(_type);
    final baseLabel = _base == CompareBase.lastMonth ? '上個月' : '前 3 個月平均';
    final thisMonth = month.year == today.year && month.month == today.month;

    return _Section(
      title: '分類比較',
      children: [
        _typeSelector(),
        const SizedBox(height: 8),
        SegmentedButton<CompareBase>(
          key: const Key('compare-base'),
          segments: const [
            ButtonSegment(value: CompareBase.lastMonth, label: Text('跟上個月比')),
            ButtonSegment(
              value: CompareBase.last3Average,
              label: Text('跟前 3 個月平均比'),
            ),
          ],
          selected: {_base},
          onSelectionChanged: (s) => setState(() => _base = s.first),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<DateTime>(
          key: const Key('compare-month'),
          isExpanded: true,
          initialValue: month,
          decoration: const InputDecoration(labelText: '比較哪個月'),
          items: [
            for (final m in months.reversed)
              DropdownMenuItem(value: m, child: Text('${m.year}年${m.month}月')),
          ],
          onChanged: (m) => setState(() => _compareMonth = m),
        ),
        if (thisMonth)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('這個月還沒過完，金額只算到今天', style: theme.textTheme.bodySmall),
          ),
        const SizedBox(height: 8),
        if (changes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              '這個月和$baseLabel都沒有$label紀錄',
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          )
        else ...[
          for (final c in shown)
            _ChangeTile(
              key: ValueKey('change-${c.category.id}'),
              change: c,
              type: _type,
              baseLabel: baseLabel,
              onTap: () {
                setState(() {
                  _categoryId = c.category.id;
                  _subcategoryId = null;
                  _selectedCategoryBucket = null;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final target = _categoryTrendKey.currentContext;
                  if (target != null && target.mounted) {
                    Scrollable.ensureVisible(
                      target,
                      duration: const Duration(milliseconds: 300),
                    );
                  }
                });
              },
            ),
          if (changes.length > 5)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showAllChanges = !_showAllChanges),
                child: Text(
                  _showAllChanges ? '只顯示前 5 個' : '顯示全部 ${changes.length} 個分類',
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _typeSelector() => SegmentedButton<TransactionType>(
    key: const Key('trend-type'),
    segments: const [
      ButtonSegment(value: TransactionType.expense, label: Text('支出')),
      ButtonSegment(value: TransactionType.income, label: Text('收入')),
    ],
    selected: {_type},
    onSelectionChanged: (s) => setState(() {
      _type = s.first;
      _categoryId = null;
      _subcategoryId = null;
      _selectedCategoryBucket = null;
    }),
  );

  // ───────────────────────── 單一分類的趨勢 ─────────────────────────

  Widget _categoryTrendSection(
    List<TransactionDetails> entries,
    StatsPeriod period,
    List<PeriodBucket> buckets,
    DateTime today,
  ) {
    final theme = Theme.of(context);
    final categoryType = _type == TransactionType.expense
        ? CategoryType.expense
        : CategoryType.income;
    final all = ref.watch(categoriesProvider(categoryType)).value ?? const [];
    final inPeriod = _inPeriod(
      [entries, period],
      () => [
        for (final e in entries)
          if (period.containsKey(e.entry.occurredOn)) e,
      ],
    );
    final ranking = _ranking([
      inPeriod,
      _type,
    ], () => categoryBreakdown(inPeriod, _type));
    final used = {for (final s in ranking) s.category.id};
    // 選項：沒隱藏的分類，加上這段期間有紀錄的（隱藏的分類也可能有舊紀錄）。
    final options = [
      for (final c in all)
        if (!c.isHidden || used.contains(c.id)) c,
    ];
    if (options.isEmpty) return const SizedBox.shrink();
    final categoryId = options.any((c) => c.id == _categoryId)
        ? _categoryId!
        : ranking.isNotEmpty
        ? ranking.first.category.id
        : options.first.id;
    final category = options.firstWhere((c) => c.id == categoryId);

    // 這段期間有紀錄的子分類（隱藏的子分類有紀錄時也要能選）。
    final usedSubs = _usedSubs([
      inPeriod,
    ], () => {for (final e in inPeriod) ?e.entry.subcategoryId});
    final subs = [
      for (final s
          in ref.watch(subcategoriesProvider).value?[categoryId] ??
              const <Subcategory>[])
        if (!s.isHidden || usedSubs.contains(s.id)) s,
    ];
    final subId = subs.any((s) => s.id == _subcategoryId)
        ? _subcategoryId
        : null;

    final values = _categoryValues(
      [entries, buckets, _type, categoryId, subId],
      () => categoryBucketTotals(
        entries,
        buckets,
        _type,
        categoryId,
        subcategoryId: subId,
      ),
    );
    final average = averageOf(values, averageIndices(buckets, today));
    final maxValue = values.fold(0, math.max);
    final maxIndex = values.indexOf(maxValue);
    // 長條上方要放數值，留一點空間。
    final scale = niceScale(0, maxValue * 1.15);
    final bottomReserved = bottomTitleHeight(context);
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tipStyle = tooltipTextStyle(theme);
    final color = categoryColor(context, category.color);
    final name = subId == null
        ? category.name
        : '${category.name}・${subs.firstWhere((s) => s.id == subId).name}';
    final selected = _selectedCategoryBucket;
    final summary = maxValue == 0
        ? '$name每月趨勢圖，這段期間沒有紀錄'
        : '$name每月趨勢圖，平均每月 ${formatMoney(average)} 元，'
              '最高是 ${buckets[maxIndex].label} ${formatMoney(maxValue)} 元';

    return _Section(
      key: _categoryTrendKey,
      title: '單一分類的趨勢',
      children: [
        DropdownButtonFormField<int>(
          key: ValueKey('trend-category-$_type'),
          isExpanded: true,
          initialValue: categoryId,
          decoration: const InputDecoration(labelText: '分類'),
          items: [
            for (final c in options)
              DropdownMenuItem(
                value: c.id,
                child: Text(c.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => setState(() {
            _categoryId = id;
            _subcategoryId = null;
            _selectedCategoryBucket = null;
          }),
        ),
        if (subs.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int?>(
            key: ValueKey('trend-subcategory-$categoryId'),
            isExpanded: true,
            initialValue: subId,
            decoration: const InputDecoration(labelText: '子分類'),
            items: [
              const DropdownMenuItem(value: null, child: Text('全部子分類')),
              for (final s in subs)
                DropdownMenuItem(
                  value: s.id,
                  child: Text(s.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() {
              _subcategoryId = id;
              _selectedCategoryBucket = null;
            }),
          ),
        ],
        const SizedBox(height: 12),
        Semantics(
          container: true,
          label: summary,
          excludeSemantics: true,
          child: ChartWithAxis(
            scale: scale,
            count: buckets.length,
            // 每根長條上方要放得下「9.6千」（字體放大時由 ChartWithAxis 加寬）。
            perItem: 36,
            height: 160 + bottomReserved,
            bottomReserved: bottomReserved,
            chart: BarChart(
              key: const Key('category-trend-bars'),
              BarChartData(
                maxY: scale.max,
                minY: 0,
                barTouchData: BarTouchData(
                  handleBuiltInTouches: false,
                  touchExtraThreshold: columnTouch(10),
                  // 每根長條上方都標數值（透明底）；點到的那根改成深色的提示框，寫完整金額。
                  touchTooltipData: barTooltip(
                    theme,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    margin: 2,
                    background: (group) => group.x == selected
                        ? theme.colorScheme.inverseSurface
                        : Colors.transparent,
                    item: (group, rod) => group.x == selected
                        ? BarTooltipItem(
                            '${buckets[group.x].label}\n'
                            '${formatMoneyWithSign(values[group.x])}',
                            tipStyle,
                          )
                        : BarTooltipItem(
                            formatBarLabel(values[group.x]),
                            labelStyle,
                          ),
                  ),
                  touchCallback: (event, response) {
                    if (event is! FlTapUpEvent) return;
                    final i = response?.spot?.touchedBarGroupIndex;
                    setState(
                      () => _selectedCategoryBucket =
                          i == _selectedCategoryBucket ? null : i,
                    );
                  },
                ),
                barGroups: [
                  for (var i = 0; i < buckets.length; i++)
                    BarChartGroupData(
                      x: i,
                      showingTooltipIndicators: values[i] > 0 || i == selected
                          ? [0]
                          : [],
                      barRods: [
                        BarChartRodData(
                          toY: values[i].toDouble(),
                          width: 14,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2),
                          ),
                          color: color.withValues(
                            alpha: _alpha(i, selected, buckets[i], today),
                          ),
                        ),
                      ],
                    ),
                ],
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
                titlesData: _titles(context, buckets, bottomReserved),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          selected != null
              ? '${buckets[selected].label}：${formatMoneyWithSign(values[selected])}'
              : maxValue == 0
              ? '這段期間沒有「$name」的紀錄'
              : '平均每月 ${formatMoneyWithSign(average)}・'
                    '最高 ${buckets[maxIndex].label} ${formatMoneyWithSign(maxValue)}',
          key: const Key('category-trend-caption'),
        ),
      ],
    );
  }

  // ───────────────────────── 淨資產走勢 ─────────────────────────

  Widget _netWorthSection(
    List<TransactionDetails> entries,
    StatsPeriod period,
    List<PeriodBucket> buckets,
    DateTime today,
  ) {
    final theme = Theme.of(context);
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    if (accounts.isEmpty) return const SizedBox.shrink();
    final hide =
        ref.watch(accountViewSettingsProvider).value?.hideAmounts ?? false;
    String money(int v) => hide ? hiddenAmount : formatMoneyWithSign(v);

    final points = _netWorth([
      accounts,
      entries,
      buckets,
      today,
    ], () => netWorthSeries(accounts, entries, buckets, today));
    final present = [
      for (var i = 0; i < points.length; i++)
        if (points[i] != null) i,
    ];
    if (present.isEmpty) {
      return const _Section(title: '淨資產走勢', children: [Text('這段期間還沒開始')]);
    }
    final netColor = theme.colorScheme.primary;
    // 資產、負債的線用淡色；深色背景上太淡會看不見。
    final faded = theme.brightness == Brightness.dark ? 0.75 : 0.5;
    final values = [
      for (final i in present) ...[
        points[i]!.assets,
        points[i]!.liabilities,
        points[i]!.net,
      ],
    ];
    final scale = niceScale(values.reduce(math.min), values.reduce(math.max));
    final bottomReserved = bottomTitleHeight(context);
    final tipStyle = tooltipTextStyle(theme);

    LineChartBarData line(
      int Function(NetWorthPoint p) pick,
      Color color,
      double width,
    ) => LineChartBarData(
      spots: [
        for (final i in present)
          FlSpot(i.toDouble(), pick(points[i]!).toDouble()),
      ],
      color: color,
      barWidth: width,
      dotData: FlDotData(show: present.length <= 24),
    );

    final selected =
        _selectedNetWorth != null && points[_selectedNetWorth!] != null
        ? _selectedNetWorth
        : null;
    final index = selected ?? present.last;
    final bars = [
      line(
        (p) => p.assets,
        AmountColors.incomeOf(context).withValues(alpha: faded),
        1.5,
      ),
      line(
        (p) => p.liabilities,
        AmountColors.expenseOf(context).withValues(alpha: faded),
        1.5,
      ),
      line((p) => p.net, netColor, 3),
    ];
    final netBar = bars.last;
    final point = points[index]!;
    final last = points[present.last]!;
    final summary = hide
        ? '淨資產走勢圖，金額已隱藏'
        : '淨資產走勢圖，${period.rangeText}，'
              '最後是 ${formatMoney(last.net)} 元';

    return _Section(
      title: '淨資產走勢',
      children: [
        Wrap(
          spacing: 12,
          children: [
            _LegendDot(color: netColor, label: '淨資產'),
            _LegendDot(
              color: AmountColors.incomeOf(context).withValues(alpha: faded),
              label: '資產',
            ),
            _LegendDot(
              color: AmountColors.expenseOf(context).withValues(alpha: faded),
              label: '負債',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          label: summary,
          excludeSemantics: true,
          child: ChartWithAxis(
            scale: scale,
            count: buckets.length,
            perItem: 44,
            height: 170 + bottomReserved,
            bottomReserved: bottomReserved,
            hideLabels: hide,
            chart: LineChart(
              key: const Key('net-worth-chart'),
              LineChartData(
                // 頭尾各留半格，第一個和最後一個月份的文字才不會被切掉。
                minX: -0.5,
                maxX: buckets.length - 0.5,
                minY: scale.min,
                maxY: scale.max,
                lineTouchData: LineTouchData(
                  handleBuiltInTouches: false,
                  touchSpotThreshold: 24,
                  touchCallback: (event, response) {
                    if (event is! FlTapUpEvent) return;
                    final spot = response?.lineBarSpots?.firstOrNull;
                    if (spot != null) {
                      final x = spot.x.round();
                      setState(
                        () => _selectedNetWorth = x == _selectedNetWorth
                            ? null
                            : x,
                      );
                    }
                  },
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                    tooltipPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    tooltipMargin: 10,
                    maxContentWidth: 200,
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItems: (spots) => [
                      for (final s in spots)
                        LineTooltipItem(
                          '${_pointDate(points[s.x.round()]!.date)}\n'
                          '淨資產 ${money(points[s.x.round()]!.net)}\n'
                          '資產 ${money(points[s.x.round()]!.assets)}\n'
                          '負債 ${money(points[s.x.round()]!.liabilities)}',
                          tipStyle,
                          textAlign: TextAlign.start,
                        ),
                    ],
                  ),
                ),
                showingTooltipIndicators: [
                  if (selected != null)
                    ShowingTooltipIndicators([
                      LineBarSpot(
                        netBar,
                        2,
                        netBar.spots.firstWhere((s) => s.x == selected),
                      ),
                    ]),
                ],
                lineBarsData: bars,
                gridData: scale.grid(theme),
                borderData: FlBorderData(show: false),
                titlesData: _titles(context, buckets, bottomReserved),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${_pointDate(point.date)}：淨資產 ${money(point.net)}',
          key: const Key('net-worth-caption'),
          style: theme.textTheme.titleSmall,
        ),
        Text('資產 ${money(point.assets)}・負債 ${money(point.liabilities)}'),
        Text('只算「計入總資產」的帳戶，外幣用目前的匯率換算', style: theme.textTheme.bodySmall),
      ],
    );
  }

  String _pointDate(DateTime d) {
    final monthEnd = DateTime(d.year, d.month + 1, 0).day == d.day;
    return monthEnd
        ? '${d.year}年${d.month}月底'
        : '${d.year}年${d.month}月${d.day}日';
  }
}

// ───────────────────────── 共用的小元件 ─────────────────────────

/// 圖表下方的月份（每年 1 月和第一段加年份）。縱軸由 [ChartWithAxis] 畫。
FlTitlesData _titles(
  BuildContext context,
  List<PeriodBucket> buckets,
  double bottomReserved,
) {
  final style = Theme.of(context).textTheme.labelSmall;
  return FlTitlesData(
    topTitles: noAxisTitles,
    rightTitles: noAxisTitles,
    leftTitles: noAxisTitles,
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        interval: 1,
        reservedSize: bottomReserved,
        getTitlesWidget: (value, meta) {
          final i = value.round();
          if (i < 0 || i >= buckets.length || (value - i).abs() > 0.01) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(
              buckets[i].axisLabel(first: i == 0),
              textAlign: TextAlign.center,
              style: style,
            ),
          );
        },
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// 分類比較的一列：分類、這個月和基準的金額、差多少。
class _ChangeTile extends StatelessWidget {
  const _ChangeTile({
    super.key,
    required this.change,
    required this.type,
    required this.baseLabel,
    required this.onTap,
  });

  final CategoryChange change;
  final TransactionType type;
  final String baseLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = change;
    final color = Color(c.category.color);
    // 支出變多是壞事（紅）、收入變多是好事（綠）。
    final worse = type == TransactionType.expense ? c.diff > 0 : c.diff < 0;
    final diffColor = c.diff == 0
        ? theme.colorScheme.outline
        : worse
        ? AmountColors.expenseOf(context)
        : AmountColors.incomeOf(context);
    final sign = c.diff > 0
        ? '+'
        : c.diff < 0
        ? '-'
        : '';
    final ratio = c.ratio;
    final ratioText = ratio == null
        ? '新出現'
        : '$sign${(ratio.abs() * 100).toStringAsFixed(0)}%';
    final diffText = c.diff == 0
        ? '一樣'
        : '$sign\$${formatMoney(c.diff.abs())}（$ratioText）';

    // 金額放在副標題，不放 trailing：窄螢幕、大字體時才不會擠爆。
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(iconForCategory(c.category.icon), color: color),
      ),
      title: Text(c.category.name),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text:
                  '這個月 ${formatMoneyWithSign(c.current)}・$baseLabel ${formatMoneyWithSign(c.base)}\n',
            ),
            TextSpan(
              text: diffText,
              style: TextStyle(color: diffColor, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
      onTap: onTap,
    );
  }
}
