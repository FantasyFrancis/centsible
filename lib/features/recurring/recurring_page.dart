import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/recurring/progress.dart';
import '../../data/recurring/schedule.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../records/amount_text.dart';
import '../records/transaction_form_page.dart';
import 'recurring_confirm_page.dart';
import 'recurring_seed.dart';
import 'recurring_suggestions_page.dart';

/// 開啟固定收支的表單（新增或編輯），關閉後顯示提示。
Future<void> openRecurringForm(
  BuildContext context, {
  RecurringRule? rule,
  RecurringSeed? seed,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await Navigator.of(context).push<FormResult>(
    MaterialPageRoute(
      builder: (_) => TransactionFormPage.recurring(rule: rule, seed: seed),
    ),
  );
  final message = switch (result) {
    FormResult.created => '已新增固定收支',
    FormResult.updated => '已更新固定收支',
    FormResult.deleted => '已刪除固定收支',
    null => null,
  };
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 固定收支清單：「更多 → 固定收支」。
///
/// 階段 18 改版：上方是總計卡片（分期還要繳、每月固定要付），
/// 下面依「分期・有期限／每月固定支出／轉帳／收入／暫停・已結束」分組，每組標題旁有小計。
class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider);
    final pending = ref.watch(pendingRecurringProvider);
    final accounts = {
      for (final a in ref.watch(allAccountsProvider).value ?? const <Account>[])
        a.id: a,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('固定收支'),
        actions: [
          IconButton(
            tooltip: '從紀錄找出建議',
            icon: const Icon(Icons.lightbulb_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const RecurringSuggestionsPage(),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-recurring',
        tooltip: '新增固定收支',
        onPressed: () => openRecurringForm(context),
        child: const Icon(Icons.add),
      ),
      body: ReadableWidth(
        child: rules.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('讀取失敗：$error')),
          data: (rules) {
            final groups = <RecurringGroup, List<RecurringRule>>{};
            for (final rule in rules) {
              groups.putIfAbsent(groupOf(rule), () => []).add(rule);
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                if (pending.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: Text('${pending.length} 筆到期，等你確認金額'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const RecurringConfirmPage(),
                        ),
                      ),
                    ),
                  ),
                if (rules.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      '每月的車貸、訂閱、薪水這類固定的收支，設定好之後，'
                      '打開 App 時會把到期的自動記入。右上角的燈泡可以從你的紀錄找出建議。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: Text('還沒有固定收支')),
                  ),
                ] else
                  _TotalsCard(rules: rules, accounts: accounts),
                for (final group in RecurringGroup.values)
                  if (groups[group] case final list?)
                    _GroupSection(
                      group: group,
                      rules: list,
                      accounts: accounts,
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 一組：標題（左）與小計（右），下面一張卡片裝這組的每一項。
class _GroupSection extends StatelessWidget {
  const _GroupSection({
    required this.group,
    required this.rules,
    required this.accounts,
  });

  final RecurringGroup group;
  final List<RecurringRule> rules;
  final Map<int, Account> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtotal = group == RecurringGroup.inactive
        ? null
        : groupSubtotal(group, rules, accounts);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final strong = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.bold,
      color: group == RecurringGroup.income
          ? AmountColors.incomeOf(context)
          : theme.colorScheme.onSurface,
    );
    Widget? subtotalText;
    if (subtotal != null && (subtotal.amount > 0 || subtotal.variable > 0)) {
      final amount = group == RecurringGroup.income
          ? '+${formatMoneyWithSign(subtotal.amount)}'
          : formatMoneyWithSign(subtotal.amount);
      final hasAmount = subtotal.amount > 0;
      final extra = subtotal.variable == 0
          ? ''
          : hasAmount
          ? '・${subtotal.variable} 項另計'
          : '${subtotal.variable} 項金額不固定';
      subtotalText = Text.rich(
        key: ValueKey('subtotal-${group.name}'),
        TextSpan(
          style: muted,
          children: [
            if (hasAmount && group == RecurringGroup.installment)
              const TextSpan(text: '還要繳 '),
            if (hasAmount && group != RecurringGroup.installment)
              const TextSpan(text: '≈ '),
            if (hasAmount) TextSpan(text: amount, style: strong),
            if (hasAmount && group != RecurringGroup.installment)
              const TextSpan(text: '／月'),
            TextSpan(text: extra),
          ],
        ),
        textAlign: TextAlign.end,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                group.label,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: subtotalText ?? const SizedBox.shrink()),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, rule) in rules.indexed) ...[
                if (i > 0) const Divider(height: 1),
                RecurringTile(rule: rule),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 固定收支的一項：第一行名稱與金額，第二行頻率與下次日期；
/// 有結束日期的多一條進度條，下面寫期數和還要繳多少。
class RecurringTile extends ConsumerWidget {
  const RecurringTile({super.key, required this.rule});

  final RecurringRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final account = accounts.where((a) => a.id == rule.accountId).firstOrNull;
    final currency = account?.currency ?? twd;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final inactive = !isActive(rule);
    final progress = inactive ? null : recurringProgress(rule);

    final frequency = scheduleLabel(
      rule.unit,
      rule.interval,
      rule.day,
      rule.month,
    );
    final status = rule.isPaused
        ? '暫停中'
        : rule.nextDue == null
        ? '已結束'
        : '下次 ${_short(parseDateKey(rule.nextDue!))}';

    final amount = AmountText(
      type: rule.type,
      amount: rule.amount,
      currency: currency,
      style: theme.textTheme.titleMedium,
    );

    return InkWell(
      key: ValueKey('recurring-${rule.id}'),
      onTap: () => openRecurringForm(context, rule: rule),
      child: Opacity(
        // 暫停、已結束的淡一點。
        opacity: inactive ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // 用 Wrap：窄螢幕、大字體時「先確認」標籤換到下一行，不會擠爆。
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          rule.name,
                          style: theme.textTheme.bodyLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (rule.confirmFirst) const _Tag('先確認'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: rule.confirmFirst
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('約 ', style: muted),
                                amount,
                              ],
                            )
                          : amount,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text('$frequency・$status', style: muted),
              if (progress != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    key: ValueKey('progress-${rule.id}'),
                    value: progress.total == 0
                        ? 0
                        : progress.done / progress.total,
                    minHeight: 6,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(_countText(rule, progress), style: muted),
                    _remainingText(context, rule, progress, currency, muted),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _short(DateTime d) => '${d.month}/${d.day}';

/// 進度條下面左邊的期數：共幾期的寫「24／60 期」，到某一天的寫「剩 10 次・到 2027/9」。
String _countText(RecurringRule rule, RecurringProgress progress) {
  if (rule.totalCount != null) return '${progress.done}／${progress.total} 期';
  final last = progress.last;
  return [
    '剩 ${progress.remaining} 次',
    if (last != null) '到 ${last.year}/${last.month}',
  ].join('・');
}

/// 進度條下面右邊：「還要 $288,000」；收入寫「還會收到」；金額不固定的不算。
Widget _remainingText(
  BuildContext context,
  RecurringRule rule,
  RecurringProgress progress,
  String currency,
  TextStyle? muted,
) {
  if (rule.confirmFirst) return Text('金額不固定', style: muted);
  final label = switch (rule.type) {
    TransactionType.income => '還會收到 ',
    TransactionType.transfer => '還要轉 ',
    TransactionType.expense => '還要繳 ',
  };
  return Text.rich(
    TextSpan(
      style: muted,
      children: [
        TextSpan(text: label),
        TextSpan(
          text: formatAmount(rule.amount * progress.remaining, currency),
          style: muted?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// 「先確認」這類小標籤。
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: scheme.onTertiaryContainer),
      ),
    );
  }
}

/// 清單上方的總計：兩個大數字並排（分期還要繳、每月固定要付），
/// 下面一行說明有幾項沒算進去，「怎麼算的？」點了才顯示完整說明。
class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.rules, required this.accounts});

  final List<RecurringRule> rules;
  final Map<int, Account> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = recurringTotals(rules, accounts);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget figure(String label, String value, String key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: muted),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            key: Key(key),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );

    return Card(
      key: const Key('recurring-totals'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: figure(
                      '分期還要繳',
                      formatMoneyWithSign(totals.toPay),
                      'to-pay',
                    ),
                  ),
                  const VerticalDivider(width: 24),
                  Expanded(
                    child: figure(
                      '每月固定要付',
                      '≈ ${formatMoneyWithSign(totals.monthlyOut)}',
                      'monthly-out',
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    totals.variableCount == 0
                        ? '暫停中的不算'
                        : '${totals.variableCount} 項金額不固定，沒有算進去',
                    style: muted,
                  ),
                ),
                TextButton(
                  onPressed: () => _explain(context, totals),
                  child: const Text('怎麼算的？'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static void _explain(BuildContext context, RecurringTotals totals) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('怎麼算的？'),
        content: Text(
          [
            '分期還要繳：有結束日期或期數的支出和轉帳，剩下的期數 × 每期金額。',
            '每月固定要付：使用中的支出和轉帳，平均每個月大約多少（每週的乘 52÷12，每年的除以 12）。',
            '到期先確認金額的、暫停中的不算；外幣照帳戶的匯率換成台幣。',
            if (totals.toReceive > 0)
              '另外，有結束日期的收入還會收到 ${formatMoneyWithSign(totals.toReceive)}。',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
