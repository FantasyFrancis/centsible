import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../data/database.dart';
import '../../data/recurring/schedule.dart';
import '../../data/recurring/suggestions.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../records/amount_text.dart';
import 'recurring_page.dart';
import 'recurring_seed.dart';

/// 從所有紀錄找出的建議。建立了固定收支之後，對應的建議會自動消失
/// （這個 provider 也監看固定收支清單）。
final recurringSuggestionsProvider =
    FutureProvider.autoDispose<List<RecurringSuggestion>>((ref) async {
      final db = ref.watch(databaseProvider);
      final rules = await ref.watch(recurringRulesProvider.future);
      final entries = await db.select(db.transactions).get();
      return suggestRecurring(entries, rules, ref.watch(todayProvider));
    });

/// 「從紀錄找出建議」頁。
class RecurringSuggestionsPage extends ConsumerWidget {
  const RecurringSuggestionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = ref.watch(recurringSuggestionsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('可能的固定收支')),
      body: ReadableWidth(
        child: suggestions.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('讀取失敗：$error')),
          data: (list) => ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  list.isEmpty
                      ? '最近 12 個月的紀錄裡，沒有找到每個月固定出現的收支。'
                      : '最近 12 個月裡，每個月差不多同一天出現一次的紀錄。'
                            '點一項會打開新增固定收支的表單，內容已經填好，確認後儲存。'
                            '不是固定收支的不用理它。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final (i, s) in list.indexed)
                _SuggestionTile(key: ValueKey('suggestion-$i'), suggestion: s),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionTile extends ConsumerWidget {
  const _SuggestionTile({super.key, required this.suggestion});

  final RecurringSuggestion suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = suggestion;
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    String? accountName(int? id) =>
        accounts.where((a) => a.id == id).firstOrNull?.name;
    final account = accounts.where((a) => a.id == s.accountId).firstOrNull;
    final name = _nameOf(ref, s, accountName(s.toAccountId));
    final parts = [
      scheduleLabel(RepeatUnit.month, 1, s.day, null),
      '最近 12 個月有 ${s.months} 個月',
      ?accountName(s.accountId),
      if (s.amountVaries) '金額每次不同',
      '上次 ${DateFormat('M月d日', 'zh_TW').format(s.lastDate)}',
    ];

    return ListTile(
      title: Text(name),
      subtitle: Text(parts.join('・')),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AmountText(
            type: s.type,
            amount: s.amount,
            currency: account?.currency ?? twd,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      onTap: () => openRecurringForm(
        context,
        seed: RecurringSeed(
          name: name.length > 30 ? name.substring(0, 30) : name,
          type: s.type,
          amount: s.amount,
          accountId: s.accountId,
          toAccountId: s.toAccountId,
          categoryId: s.categoryId,
          subcategoryId: s.subcategoryId,
          note: s.note,
          day: s.day,
          // 金額每次不同（例如電費、信用卡費）：預設到期時先確認金額。
          confirmFirst: s.amountVaries,
        ),
      ),
    );
  }

  /// 建議的名稱：有備註用備註，否則用子分類、分類；轉帳是「轉帳到 X」。
  static String _nameOf(
    WidgetRef ref,
    RecurringSuggestion s,
    String? toAccount,
  ) {
    if (s.note.isNotEmpty) return s.note;
    if (s.type == TransactionType.transfer) return '轉帳到 ${toAccount ?? '?'}';
    final subs = ref.watch(subcategoriesProvider).value ?? const {};
    final sub = subs[s.categoryId]
        ?.where((x) => x.id == s.subcategoryId)
        .firstOrNull;
    if (sub != null) return sub.name;
    final type = s.type == TransactionType.income
        ? CategoryType.income
        : CategoryType.expense;
    return (ref.watch(categoriesProvider(type)).value ?? const [])
            .where((c) => c.id == s.categoryId)
            .firstOrNull
            ?.name ??
        '固定收支';
  }
}
