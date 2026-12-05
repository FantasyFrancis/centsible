import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/memo.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../records/amount_text.dart';
import 'period_picker.dart';
import 'stats_data.dart';
import 'stats_period.dart';
import 'stats_widgets.dart';
import 'trend_data.dart';

/// 統計的「報表」分頁：一段期間（某一年、近 12 個月、自訂）的收支、每月收支表、分類排行。
class ReportTab extends ConsumerStatefulWidget {
  const ReportTab({super.key, required this.onShowMonth});

  /// 點每月收支表的某一列時，跳到「本月」分頁看那個月。
  final ValueChanged<DateTime> onShowMonth;

  @override
  ConsumerState<ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends ConsumerState<ReportTab> {
  TransactionType _type = TransactionType.expense;

  /// 分類排行裡展開子分類的那一個。
  int? _selected;

  // 只在資料或期間改變時重算（階段 14 效能），點一列展開時不必重算。
  final _buckets = Memo<List<PeriodBucket>>();
  final _inPeriod = Memo<List<TransactionDetails>>();
  final _rows = Memo<List<PeriodTotals>>();
  final _slices = Memo<List<CategorySlice>>();

  @override
  Widget build(BuildContext context) {
    ref.listen(statsPeriodProvider, (_, _) => setState(() => _selected = null));
    final entriesAsync = ref.watch(allEntriesProvider);
    return entriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('讀取失敗：$error')),
      data: (entries) {
        final period = ref.watch(statsPeriodProvider);
        final buckets = _buckets([period], () => period.buckets);
        final inPeriod = _inPeriod(
          [entries, period],
          () => [
            for (final e in entries)
              if (period.containsKey(e.entry.occurredOn)) e,
          ],
        );
        final rows = _rows([
          entries,
          buckets,
        ], () => bucketTotals(entries, buckets));
        final total = sumTotals(rows);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PeriodPicker(),
            // 大螢幕：總覽和每月明細在左、分類排行在右（階段 17）。
            TwoColumns(
              first: Column(
                children: [
                  _SummaryCard(total: total),
                  _MonthlyTable(
                    buckets: buckets,
                    rows: rows,
                    total: total,
                    onTap: (b) => widget.onShowMonth(b.month),
                  ),
                ],
              ),
              divider: const Divider(height: 32),
              second: _ranking(inPeriod),
            ),
          ],
        );
      },
    );
  }

  Widget _ranking(List<TransactionDetails> inPeriod) {
    final theme = Theme.of(context);
    final slices = _slices([
      inPeriod,
      _type,
    ], () => categoryBreakdown(inPeriod, _type));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('分類排行', style: theme.textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SegmentedButton<TransactionType>(
            key: const Key('report-type'),
            segments: const [
              ButtonSegment(value: TransactionType.expense, label: Text('支出')),
              ButtonSegment(value: TransactionType.income, label: Text('收入')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() {
              _type = s.first;
              _selected = null;
            }),
          ),
        ),
        if (slices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                '這段期間沒有${typeLabel(_type)}紀錄',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
          )
        else
          for (var i = 0; i < slices.length; i++) ...[
            CategoryLegendTile(
              key: ValueKey('rank-${slices[i].category.id}'),
              slice: slices[i],
              type: _type,
              isSelected: i == _selected,
              onTap: () =>
                  setState(() => _selected = _selected == i ? null : i),
            ),
            if (i == _selected)
              SubcategoryBreakdown(
                slices: subcategoryBreakdown(
                  inPeriod,
                  _type,
                  slices[i].category.id,
                ),
                category: slices[i].category,
                type: _type,
              ),
          ],
      ],
    );
  }
}

/// 期間的總收入、總支出、存下、儲蓄率。
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.total});

  final PeriodTotals total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rate = total.savingsRate;
    Widget item(String label, Widget value, Key key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        FittedBox(fit: BoxFit.scaleDown, key: key, child: value),
      ],
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: item(
                    '收入',
                    AmountText(
                      type: TransactionType.income,
                      amount: total.income,
                      style: theme.textTheme.titleMedium,
                    ),
                    const Key('report-income'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: item(
                    '支出',
                    AmountText(
                      type: TransactionType.expense,
                      amount: total.expense,
                      style: theme.textTheme.titleMedium,
                    ),
                    const Key('report-expense'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: item(
                    '存下',
                    Text(
                      formatMoneyWithSign(total.net),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: total.net < 0
                            ? AmountColors.expenseOf(context)
                            : null,
                      ),
                    ),
                    const Key('report-net'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: item(
                    '儲蓄率',
                    Text(
                      rate == null
                          ? '—'
                          : '${(rate * 100).toStringAsFixed(1)}%',
                      style: theme.textTheme.titleMedium,
                    ),
                    const Key('report-rate'),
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

/// 每月收支表：期間有幾個月就幾列，最後一列是合計。點一列跳到那個月。
class _MonthlyTable extends StatelessWidget {
  const _MonthlyTable({
    required this.buckets,
    required this.rows,
    required this.total,
    required this.onTap,
  });

  final List<PeriodBucket> buckets;
  final List<PeriodTotals> rows;
  final PeriodTotals total;
  final ValueChanged<PeriodBucket> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('每月收支', style: theme.textTheme.titleMedium),
          Text('點一列可以看那個月的分類和每日統計', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          _row(
            context,
            cells: [
              Text('月份', style: header),
              Text('收入', style: header),
              Text('支出', style: header),
              Text('存下', style: header),
            ],
          ),
          const Divider(height: 8),
          for (var i = 0; i < buckets.length; i++)
            InkWell(
              key: ValueKey('report-row-$i'),
              onTap: () => onTap(buckets[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _row(
                  context,
                  cells: [
                    Text(buckets[i].label),
                    Text(formatMoney(rows[i].income)),
                    Text(formatMoney(rows[i].expense)),
                    Text(
                      formatMoney(rows[i].net),
                      style: rows[i].net < 0
                          ? TextStyle(color: AmountColors.expenseOf(context))
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 8),
          Padding(
            key: const Key('report-total-row'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontWeight: FontWeight.bold),
              child: _row(
                context,
                cells: [
                  const Text('合計'),
                  Text(formatMoney(total.income)),
                  Text(formatMoney(total.expense)),
                  Text(
                    formatMoney(total.net),
                    style: total.net < 0
                        ? TextStyle(color: AmountColors.expenseOf(context))
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 四欄：月份靠左，金額靠右。每一格太長時縮小，不會擠爆。
  Widget _row(BuildContext context, {required List<Widget> cells}) {
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            flex: i == 0 ? 4 : 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: i == 0
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd,
              child: cells[i],
            ),
          ),
        ],
      ],
    );
  }
}
