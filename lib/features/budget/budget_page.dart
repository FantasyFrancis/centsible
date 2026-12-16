import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';

/// 預算設定：每月總預算，以及支出主分類各自的預算。
///
/// 預算不分月份：設一次，每個月都用同一個金額。金額是台幣。
class BudgetPage extends ConsumerWidget {
  const BudgetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final budgets = ref.watch(budgetsProvider).value ?? const <Budget>[];
    final categories =
        ref.watch(categoriesProvider(CategoryType.expense)).value ??
        const <Category>[];
    final byCategory = {for (final b in budgets) b.categoryId: b.amount};
    final total = byCategory[null];
    final categorySum = budgets
        .where((b) => b.categoryId != null)
        .fold(0, (sum, b) => sum + b.amount);
    // 隱藏的分類不顯示，除非已經設了預算（才能移除）。
    final shown = [
      for (final c in categories)
        if (!c.isHidden || byCategory.containsKey(c.id)) c,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('預算')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                '設定每個月最多花多少，「統計 → 本月」會顯示這個月還能花多少。'
                '設一次每個月都適用；還沒到期的固定支出會先扣掉。',
                style: theme.textTheme.bodySmall,
              ),
            ),
            ListTile(
              key: const Key('budget-total'),
              leading: const Icon(Icons.savings_outlined),
              title: const Text('每月總預算'),
              subtitle: Text(
                total == null ? '未設定' : formatMoneyWithSign(total),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(context, ref, null, '每月總預算', total),
            ),
            if (total != null && categorySum > total)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '分類預算加起來 ${formatMoneyWithSign(categorySum)}，比總預算多',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('分類預算', style: theme.textTheme.titleSmall),
            ),
            for (final c in shown)
              ListTile(
                key: ValueKey('budget-category-${c.id}'),
                leading: CircleAvatar(
                  backgroundColor: categoryColor(
                    context,
                    c.color,
                  ).withValues(alpha: 0.15),
                  child: Icon(
                    iconForCategory(c.icon),
                    color: categoryColor(context, c.color),
                  ),
                ),
                title: Text(c.name),
                subtitle: Text(
                  byCategory.containsKey(c.id)
                      ? formatMoneyWithSign(byCategory[c.id]!)
                      : '未設定',
                ),
                onTap: () =>
                    _edit(context, ref, c.id, c.name, byCategory[c.id]),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    int? categoryId,
    String title,
    int? current,
  ) async {
    final result = await showDialog<_BudgetEdit>(
      context: context,
      builder: (_) => _BudgetDialog(title: title, current: current),
    );
    if (result == null) return;
    final dao = ref.read(databaseProvider).budgetsDao;
    if (result.amount == null) {
      await dao.removeBudget(categoryId: categoryId);
    } else {
      await dao.setBudget(categoryId: categoryId, amount: result.amount!);
    }
  }
}

/// 對話框的結果：amount 是 null 代表移除。
class _BudgetEdit {
  const _BudgetEdit(this.amount);
  final int? amount;
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.title, required this.current});

  final String title;
  final int? current;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final _controller = TextEditingController(
    text: widget.current?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final amount = int.tryParse(_controller.text.replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = '請輸入大於 0 的金額');
      return;
    }
    Navigator.of(context).pop(_BudgetEdit(amount));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('budget-amount'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: '每月金額',
          prefixText: r'$',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(const _BudgetEdit(null)),
            child: const Text('移除'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('儲存')),
      ],
    );
  }
}
