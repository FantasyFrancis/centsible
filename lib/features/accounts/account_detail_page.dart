import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../data/daos/accounts_dao.dart';
import '../../data/daos/transactions_dao.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../common/month_switcher.dart';
import '../records/amount_text.dart';
import '../records/records_widgets.dart';
import 'account_form_page.dart';
import 'account_ledger.dart';
import 'account_view_settings.dart';
import 'accounts_page.dart' show openAccountForm;

/// 帳戶明細（階段 16）：目前餘額、某個月或全部的流入流出、每一筆紀錄和「這筆之後的餘額」。
///
/// 從帳戶頁點一個帳戶進來；編輯帳戶改成右上角的 ✎。
/// 月份是這一頁自己的，不影響明細頁、統計頁正在看的月份。
class AccountDetailPage extends ConsumerStatefulWidget {
  const AccountDetailPage({super.key, required this.accountId});

  final int accountId;

  @override
  ConsumerState<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends ConsumerState<AccountDetailPage> {
  /// true：只看某個月；false：全部紀錄。
  bool _byMonth = true;
  late DateTime _month = _thisMonth;

  DateTime get _thisMonth {
    final today = ref.read(todayProvider);
    return DateTime(today.year, today.month);
  }

  void _shiftMonth(int delta) =>
      setState(() => _month = DateTime(_month.year, _month.month + delta));

  @override
  Widget build(BuildContext context) {
    final balances = ref.watch(accountBalancesProvider);
    final entries = ref.watch(accountEntriesProvider(widget.accountId));
    final hide =
        ref.watch(accountViewSettingsProvider).value?.hideAmounts ?? false;
    final item = balances.value
        ?.where((b) => b.account.id == widget.accountId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(item?.account.name ?? '帳戶明細'),
        actions: [
          if (item != null)
            IconButton(
              key: const Key('edit-account'),
              tooltip: '編輯帳戶',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(item),
            ),
        ],
      ),
      body: ReadableWidth(
        child: switch ((balances, entries)) {
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) => Center(child: Text('讀取失敗：$error')),
          (AsyncData(), AsyncData()) when item == null => const Center(
            child: Text('找不到這個帳戶'),
          ),
          (AsyncData(), AsyncData(value: final list)) => _body(
            item!,
            list,
            hide,
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Future<void> _edit(AccountWithBalance item) async {
    final result = await openAccountForm(context, initial: item);
    if (result == AccountFormResult.deleted && mounted) {
      Navigator.of(context).pop();
    }
  }

  Widget _body(
    AccountWithBalance item,
    List<TransactionDetails> entries,
    bool hide,
  ) {
    final account = item.account;
    final ledger = buildLedger(account, entries);
    final summary = summarize(account, ledger, month: _byMonth ? _month : null);
    // 新的在前，再切成一天一組。
    final rows = summary.rows.reversed.toList();
    final days = <List<LedgerRow>>[];
    for (final row in rows) {
      if (days.isEmpty || days.last.first.dateKey != row.dateKey) {
        days.add([row]);
      } else {
        days.last.add(row);
      }
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _Header(
            item: item,
            summary: summary,
            byMonth: _byMonth,
            hide: hide,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: SegmentedButton<bool>(
              key: const Key('ledger-period'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('某個月')),
                ButtonSegment(value: false, label: Text('全部紀錄')),
              ],
              selected: {_byMonth},
              onSelectionChanged: (s) => setState(() => _byMonth = s.single),
            ),
          ),
        ),
        if (_byMonth)
          SliverToBoxAdapter(
            child: Center(
              child: MonthSwitcher(
                month: _month,
                onPrevious: () => _shiftMonth(-1),
                onNext: () => _shiftMonth(1),
                onReset: () => setState(() => _month = _thisMonth),
              ),
            ),
          ),
        if (days.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  _byMonth ? '這個月沒有紀錄' : '這個帳戶還沒有紀錄',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: days.length,
            itemBuilder: (context, i) => _DaySection(
              rows: days[i],
              currentYear: ref.read(todayProvider).year,
              currency: account.currency,
              hide: hide,
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// 目前餘額，以及這段期間的流入、流出、期間結束時的餘額。
class _Header extends StatelessWidget {
  const _Header({
    required this.item,
    required this.summary,
    required this.byMonth,
    required this.hide,
  });

  final AccountWithBalance item;
  final LedgerSummary summary;
  final bool byMonth;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = item.account;
    String money(int v) => hide ? hiddenAmount : account.format(v);
    const tabular = [FontFeature.tabularFigures()];

    Widget column(String label, String value, {Color? color, Key? key}) =>
        Expanded(
          child: Column(
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    key: key,
                    maxLines: 1,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: color,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
        child: Column(
          children: [
            Text('目前餘額', style: theme.textTheme.labelMedium),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(item.balance),
                key: const Key('ledger-balance'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: item.balance < 0 && !hide
                      ? AmountColors.expenseOf(context)
                      : null,
                  fontFeatures: tabular,
                ),
              ),
            ),
            if (account.isForeign && !hide)
              Text(
                '約 ${formatAmount(item.twdBalance, twd)}',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                column(
                  '流入',
                  '+${formatAmount(summary.inflow, account.currency)}',
                  color: AmountColors.incomeOf(context),
                  key: const Key('ledger-inflow'),
                ),
                column(
                  '流出',
                  '-${formatAmount(summary.outflow, account.currency)}',
                  color: AmountColors.expenseOf(context),
                  key: const Key('ledger-outflow'),
                ),
                if (byMonth)
                  column(
                    '月底餘額',
                    money(summary.endBalance),
                    key: const Key('ledger-end'),
                  )
                else
                  column(
                    '期初餘額',
                    money(summary.startBalance),
                    key: const Key('ledger-start'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 一天的紀錄：日期標題（附當天這個帳戶的增減）加上每一筆。
class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.rows,
    required this.currentYear,
    required this.currency,
    required this.hide,
  });

  final List<LedgerRow> rows;
  final int currentYear;
  final String currency;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final net = rows.fold(0, (sum, r) => sum + r.change);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayHeader(
          dateKey: rows.first.dateKey,
          currentYear: currentYear,
          trailing: Text(
            '${net > 0 ? '+' : ''}${formatAmount(net, currency)}',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
        for (final r in rows)
          EntryTile(
            key: ValueKey('ledger-${r.item.entry.id}'),
            item: r.item,
            change: r.change,
            balanceAfter: r.balanceAfter,
            currency: currency,
            hideBalance: hide,
          ),
      ],
    );
  }
}
