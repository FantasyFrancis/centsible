import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../core/money.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/tables.dart';
import 'amount_text.dart';
import 'records_page.dart' show openTransactionForm;
import 'records_summary.dart';

// 列表檢視和月曆檢視共用的元件。

/// 月摘要：收入、支出、結餘。
class MonthSummaryCard extends StatelessWidget {
  const MonthSummaryCard({super.key, required this.totals});

  final Totals totals;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget column(String label, String value, Color? color) => Expanded(
      child: Column(
        children: [
          Text(label, style: textTheme.labelMedium),
          const SizedBox(height: 4),
          // 金額保持一行，放不下就縮小，不要折成好幾行把卡片撐得很高。
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: textTheme.titleMedium?.copyWith(
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            column(
              '收入',
              formatMoneyWithSign(totals.income),
              AmountColors.incomeOf(context),
            ),
            column(
              '支出',
              formatMoneyWithSign(totals.expense),
              AmountColors.expenseOf(context),
            ),
            column('結餘', formatMoneyWithSign(totals.net), null),
          ],
        ),
      ),
    );
  }
}

/// 一天的紀錄：日期標題（附當天收支）加上每一筆紀錄。
class DaySection extends StatelessWidget {
  const DaySection({super.key, required this.group, this.currentYear});

  final DayGroup group;

  /// 見 [DayHeader.currentYear]。搜尋結果會跨年，要傳。
  final int? currentYear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = group.totals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayHeader(
          dateKey: group.dateKey,
          currentYear: currentYear,
          trailing: Row(
            children: [
              if (totals.income > 0)
                AmountText(
                  type: TransactionType.income,
                  amount: totals.income,
                  style: theme.textTheme.labelMedium,
                ),
              if (totals.income > 0 && totals.expense > 0)
                const SizedBox(width: 12),
              if (totals.expense > 0)
                AmountText(
                  type: TransactionType.expense,
                  amount: totals.expense,
                  style: theme.textTheme.labelMedium,
                ),
            ],
          ),
        ),
        for (final item in group.items) EntryTile(item: item),
      ],
    );
  }
}

/// 日期標題列：「11月28日 星期六」，右邊放當天的金額。
/// 明細頁和帳戶明細頁（階段 16）共用。
class DayHeader extends StatelessWidget {
  const DayHeader({
    super.key,
    required this.dateKey,
    required this.trailing,
    this.currentYear,
  });

  final String dateKey;
  final Widget trailing;

  /// 有傳的時候，不是這一年的日期前面加上年份（帳戶明細的「全部紀錄」會跨年）。
  final int? currentYear;

  String _dateLabel(DateTime date) {
    final pattern = currentYear != null && date.year != currentYear
        ? 'y年M月d日 EEEE'
        : 'M月d日 EEEE';
    return DateFormat(pattern, 'zh_TW').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          // 日期和金額各自可以縮：螢幕窄、字體放大或金額很大時，
          // 日期太長就用「…」截斷，金額則整體縮小，都不會超出畫面。
          Expanded(
            child: Text(
              _dateLabel(parseDateKey(dateKey)),
              style: theme.textTheme.labelLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Align 撐滿右半邊再靠右：只有 FittedBox 的話，它會縮成金額的寬度，
          // 停在右半邊的最左側，看起來像在畫面中間。
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown, // 放得下就原尺寸，放不下才縮小
                child: trailing,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一筆紀錄。點擊開啟編輯表單。
///
/// 帳戶明細頁（階段 16）傳入 [change]、[balanceAfter]：金額改成「對這個帳戶的影響」
/// （轉出是負的、轉入是正的），下面多一行「這筆之後的餘額」。
class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.item,
    this.change,
    this.balanceAfter,
    this.currency,
    this.hideBalance = false,
  });

  final TransactionDetails item;

  /// 對帳戶的影響（帳戶幣別的單位）；null 時照一般明細顯示。
  final int? change;
  final int? balanceAfter;

  /// 帳戶明細的幣別（轉入時是轉入帳戶的幣別）。
  final String? currency;

  /// 帳戶頁設定了「隱藏金額」時，餘額顯示成 ＊＊＊＊。
  final bool hideBalance;

  @override
  Widget build(BuildContext context) {
    final entry = item.entry;
    final category = item.category;
    final isTransfer = entry.type == TransactionType.transfer;

    final color = isTransfer
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : Color(category!.color);
    final icon = isTransfer
        ? Icons.swap_horiz
        : iconForCategory(category!.icon);
    final title = isTransfer ? '轉帳' : item.categoryLabel;
    final accountText = isTransfer
        ? '${item.account.name} → ${item.toAccount?.name ?? '?'}'
        : item.account.name;
    final subtitle = entry.note.isEmpty
        ? accountText
        : '${entry.note}・$accountText';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(icon, color: color),
      ),
      title: entry.recurringId == null
          ? Text(title)
          : Row(
              children: [
                Flexible(child: Text(title)),
                const SizedBox(width: 4),
                // 由固定收支自動記入的紀錄。
                Icon(
                  Icons.repeat,
                  size: 16,
                  semanticLabel: '固定收支',
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      // 金額最多佔 160 寬，超過就縮小。ListTile 的右側不能比整列還寬，
      // 否則會直接出錯（例如 $99,999,999 加上放大的系統字體）。
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: change == null
              ? AmountText(
                  type: entry.type,
                  amount: entry.amount,
                  currency: item.account.currency,
                  style: Theme.of(context).textTheme.titleMedium,
                )
              : _ledgerAmount(context),
        ),
      ),
      onTap: () => openTransactionForm(context, initial: item),
    );
  }

  Widget _ledgerAmount(BuildContext context) {
    final theme = Theme.of(context);
    final code = currency ?? item.account.currency;
    final value = change!;
    final sign = value < 0 ? '-' : '+';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$sign${formatAmount(value.abs(), code, showSign: false)}',
          style: theme.textTheme.titleMedium?.copyWith(
            color: AmountColors.of(context, item.entry.type),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (balanceAfter != null)
          Text(
            '餘額 ${hideBalance ? '＊＊＊＊' : formatAmount(balanceAfter!, code)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }
}
