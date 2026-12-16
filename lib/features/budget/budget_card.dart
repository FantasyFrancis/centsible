import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/money.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../data/recurring/progress.dart';
import '../../providers.dart';
import '../records/amount_text.dart';
import 'budget_data.dart';
import 'budget_page.dart';

/// 「統計 → 本月」最上面的預算：這個月還能花多少。
///
/// 沒有設預算時只有一列「設定預算」的入口。
class BudgetCard extends ConsumerWidget {
  const BudgetCard({super.key, required this.entries, required this.month});

  /// 這個月的紀錄（和圓餅圖同一份）。
  final List<TransactionDetails> entries;
  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = ref.watch(budgetsProvider).value ?? const <Budget>[];
    if (budgets.isEmpty) {
      // 不用 ListTile：這裡只是一個小入口，不要和下面的分類清單搶目光。
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton.icon(
            key: const Key('budget-setup'),
            icon: const Icon(Icons.savings_outlined, size: 18),
            label: const Text('設定每月預算'),
            onPressed: () => _openSettings(context),
          ),
        ),
      );
    }
    final today = ref.watch(todayProvider);
    final rules = ref.watch(recurringRulesProvider).value ?? const [];
    final accounts = {
      for (final a in ref.watch(allAccountsProvider).value ?? const <Account>[])
        a.id: a,
    };
    final categories =
        ref.watch(categoriesProvider(CategoryType.expense)).value ??
        const <Category>[];
    final lines = budgetLines(
      budgets: budgets,
      entries: entries,
      categories: categories,
      upcoming: upcomingExpenses(rules, accounts, month, today),
    );
    final elapsed = monthElapsed(month, today);
    final isThisMonth = month.year == today.year && month.month == today.month;
    final daysLeft = isThisMonth
        ? DateTime(today.year, today.month + 1, 0).day - today.day + 1
        : 0;
    final theme = Theme.of(context);

    return Card(
      key: const Key('budget-card'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('預算', style: theme.textTheme.titleMedium)),
                IconButton(
                  tooltip: '設定預算',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _openSettings(context),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (lines.total case final total?)
                    _TotalSection(
                      line: total,
                      elapsed: elapsed,
                      daysLeft: daysLeft,
                    ),
                  if (lines.total != null && lines.categories.isNotEmpty)
                    const SizedBox(height: 12),
                  for (final line in lines.categories)
                    _CategoryRow(line: line, elapsed: elapsed),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _openSettings(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const BudgetPage()));
  }
}

/// 總預算：還能花多少（大字）、長條、已花與固定支出的說明。
class _TotalSection extends StatelessWidget {
  const _TotalSection({
    required this.line,
    required this.elapsed,
    required this.daysLeft,
  });

  final BudgetLine line;
  final double elapsed;
  final int daysLeft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final over = line.left < 0;
    final details = [
      '已花 ${formatMoneyWithSign(line.spent)}／${formatMoneyWithSign(line.budget)}',
      if (line.upcoming > 0) '還沒到期的固定支出 ${formatMoneyWithSign(line.upcoming)}',
      if (!over && daysLeft > 0 && line.left > 0)
        '平均每天 ${formatMoneyWithSign(line.left ~/ daysLeft)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(over ? '超支' : '還能花', style: theme.textTheme.bodyMedium),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatMoneyWithSign(line.left.abs()),
                  key: const Key('budget-left'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: over ? AmountColors.expenseOf(context) : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        BudgetBar(line: line, elapsed: elapsed, height: 10),
        const SizedBox(height: 6),
        Text(details.join('・'), style: theme.textTheme.bodySmall),
        if (spendingTooFast(line, elapsed) && elapsed > 0 && elapsed < 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '這個月過了 ${(elapsed * 100).round()}%，錢花了 '
              '${(line.spentRatio * 100).round()}%，有點快',
              key: const Key('budget-too-fast'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

/// 分類預算的一列：圖示、名稱、還剩多少，下面一條長條。
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.line, required this.elapsed});

  final BudgetLine line;
  final double elapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = line.category!;
    final color = categoryColor(context, category.color);
    final over = line.left < 0;
    return Padding(
      key: ValueKey('budget-row-${category.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(iconForCategory(category.icon), size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(category.name, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    over
                        ? '超支 ${formatMoneyWithSign(-line.left)}'
                        : '還剩 ${formatMoneyWithSign(line.left)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: over ? AmountColors.expenseOf(context) : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          BudgetBar(line: line, elapsed: elapsed, height: 6, color: color),
        ],
      ),
    );
  }
}

/// 預算長條：深色是已花，淺色是還沒到期的固定支出，細線是今天在這個月的位置。
/// 超支時整條變紅。
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    super.key,
    required this.line,
    required this.elapsed,
    this.height = 8,
    this.color,
  });

  final BudgetLine line;
  final double elapsed;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final over = line.left < 0;
    final main = over
        ? AmountColors.expenseOf(context)
        : (color ?? theme.colorScheme.primary);
    final spent = line.spentRatio.clamp(0.0, 1.0);
    final committed = line.committedRatio.clamp(0.0, 1.0);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          return Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(height / 2),
                ),
              ),
              Container(
                width: w * committed,
                decoration: BoxDecoration(
                  color: main.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(height / 2),
                ),
              ),
              Container(
                width: w * spent,
                decoration: BoxDecoration(
                  color: main,
                  borderRadius: BorderRadius.circular(height / 2),
                ),
              ),
              if (elapsed > 0 && elapsed < 1)
                Positioned(
                  left: (w * elapsed - 1).clamp(0.0, w - 2),
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
