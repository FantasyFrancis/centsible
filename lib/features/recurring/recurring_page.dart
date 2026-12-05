import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../data/database.dart';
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
class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider);
    final pending = ref.watch(pendingRecurringProvider);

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
          data: (rules) => ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              if (pending.isNotEmpty)
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  '每月的車貸、訂閱、薪水這類固定的收支，設定好之後，'
                  '打開 App 時會把到期的自動記入。右上角的燈泡可以從你的紀錄找出建議。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (rules.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('還沒有固定收支')),
                ),
              for (final rule in rules) RecurringTile(rule: rule),
            ],
          ),
        ),
      ),
    );
  }
}

/// 固定收支清單的一列。
class RecurringTile extends ConsumerWidget {
  const RecurringTile({super.key, required this.rule});

  final RecurringRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final account = accounts.where((a) => a.id == rule.accountId).firstOrNull;
    final category = _category(ref, rule.type, rule.categoryId);
    final isTransfer = rule.type == TransactionType.transfer;
    final color = isTransfer || category == null
        ? theme.colorScheme.onSurfaceVariant
        : categoryColor(context, category.color);
    final icon = isTransfer || category == null
        ? Icons.swap_horiz
        : iconForCategory(category.icon);

    final status = rule.isPaused
        ? '暫停中'
        : rule.nextDue == null
        ? '已結束'
        : '下次 ${DateFormat('M月d日', 'zh_TW').format(parseDateKey(rule.nextDue!))}';
    final parts = [
      scheduleLabel(rule.unit, rule.interval, rule.day, rule.month),
      status,
      if (rule.confirmFirst) '到期先確認',
    ];

    return ListTile(
      key: ValueKey('recurring-${rule.id}'),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(icon, color: color),
      ),
      title: Text(rule.name),
      subtitle: Text(parts.join('・')),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          // 暫停、已結束的淡一點。
          child: Opacity(
            opacity: rule.isPaused || rule.nextDue == null ? 0.4 : 1,
            child: AmountText(
              type: rule.type,
              amount: rule.amount,
              currency: account?.currency ?? twd,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
      ),
      onTap: () => openRecurringForm(context, rule: rule),
    );
  }
}

Category? _category(WidgetRef ref, TransactionType type, int? id) {
  if (id == null || type == TransactionType.transfer) return null;
  final categoryType = type == TransactionType.income
      ? CategoryType.income
      : CategoryType.expense;
  return (ref.watch(categoriesProvider(categoryType)).value ?? const [])
      .where((c) => c.id == id)
      .firstOrNull;
}
