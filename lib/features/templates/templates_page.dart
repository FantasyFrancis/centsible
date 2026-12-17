import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';

/// 常用範本管理（階段 19）：改名稱和金額、刪除、拖曳排序。
///
/// 新增範本是在新增紀錄畫面「把這筆存成常用範本」，這裡不另外做一個表單。
class TemplatesPage extends ConsumerWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates = ref.watch(templatesProvider);
    final accounts = {
      for (final a in ref.watch(allAccountsProvider).value ?? const <Account>[])
        a.id: a,
    };
    final categories = {
      for (final type in CategoryType.values)
        for (final c
            in ref.watch(categoriesProvider(type)).value ?? const <Category>[])
          c.id: c,
    };
    final subs = {
      for (final list
          in (ref.watch(subcategoriesProvider).value ??
                  const <int, List<Subcategory>>{})
              .values)
        for (final s in list) s.id: s,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('常用範本')),
      body: ReadableWidth(
        child: switch (templates) {
          AsyncData(value: final list) when list.isEmpty => const _Empty(),
          AsyncData(value: final list) => ReorderableListView(
            padding: const EdgeInsets.only(bottom: 24),
            header: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                '在新增紀錄畫面最上面點一下就記好；長按可以先帶進表單再改。'
                '按住右邊的把手拖曳，可以調整順序。',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // onReorderItem 的 newIndex 已經扣掉被拿起來的那一項。
            onReorderItem: (from, to) {
              final ids = [for (final t in list) t.id];
              ids.insert(to, ids.removeAt(from));
              ref.read(databaseProvider).templatesDao.reorder(ids);
            },
            children: [
              for (final t in list)
                ListTile(
                  key: ValueKey('template-tile-${t.id}'),
                  title: Text(t.name),
                  subtitle: Text(
                    _describe(t, accounts, categories, subs),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatAmount(
                          t.amount,
                          accounts[t.accountId]?.currency ?? twd,
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(width: 32),
                    ],
                  ),
                  onTap: () => _edit(context, ref, t, accounts),
                ),
            ],
          ),
          AsyncError(:final error) => Center(child: Text('讀取失敗：$error')),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  /// 「支出・飲食・午餐・現金・備註」。
  static String _describe(
    QuickTemplate t,
    Map<int, Account> accounts,
    Map<int, Category> categories,
    Map<int, Subcategory> subs,
  ) {
    final account = accounts[t.accountId];
    return [
      switch (t.type) {
        TransactionType.expense => '支出',
        TransactionType.income => '收入',
        TransactionType.transfer => '轉帳',
      },
      if (t.categoryId != null) categories[t.categoryId]?.name ?? '',
      if (t.subcategoryId != null) subs[t.subcategoryId]?.name ?? '',
      if (t.type == TransactionType.transfer)
        '${account?.name ?? ''} → ${accounts[t.toAccountId]?.name ?? ''}'
      else
        account?.name ?? '',
      if (account?.isArchived ?? false) '帳戶已封存，不會出現在記帳畫面',
      if (t.note.isNotEmpty) t.note,
    ].where((s) => s.isNotEmpty).join('・');
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    QuickTemplate t,
    Map<int, Account> accounts,
  ) async {
    final code = accounts[t.accountId]?.currency ?? twd;
    final result = await showDialog<_TemplateEdit>(
      context: context,
      builder: (_) => _EditDialog(template: t, currency: code),
    );
    if (result == null || !context.mounted) return;
    final dao = ref.read(databaseProvider).templatesDao;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (result.delete) {
        await dao.deleteTemplate(t.id);
        messenger.showSnackBar(SnackBar(content: Text('已刪除「${t.name}」')));
      } else {
        await dao.updateTemplate(
          t.id,
          name: result.name,
          amount: result.amount,
        );
      }
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    }
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bookmark_add_outlined,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text('還沒有常用範本', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '像「早餐 \$60・現金」這種常記的，在新增紀錄畫面填好之後，'
            '按最上面的「把這筆存成常用範本」。之後點一下就記好。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplateEdit {
  const _TemplateEdit.update(this.name, this.amount) : delete = false;
  const _TemplateEdit.delete() : name = '', amount = 0, delete = true;

  final String name;
  final int amount;
  final bool delete;
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.template, required this.currency});

  final QuickTemplate template;
  final String currency;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _name = TextEditingController(text: widget.template.name);
  late final _amount = TextEditingController(
    text: plainAmount(widget.template.amount, widget.currency),
  );
  String? _nameError;
  String? _amountError;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final amount = parseAmount(_amount.text, widget.currency);
    setState(() {
      _nameError = name.isEmpty ? '請輸入範本名稱' : null;
      _amountError = amount == null || amount <= 0 ? '請輸入大於 0 的金額' : null;
    });
    if (_nameError != null || _amountError != null) return;
    Navigator.of(context).pop(_TemplateEdit.update(name, amount!));
  }

  @override
  Widget build(BuildContext context) {
    final currency = currencyOf(widget.currency);
    return AlertDialog(
      title: const Text('修改範本'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('template-edit-name'),
            controller: _name,
            maxLength: 20,
            decoration: InputDecoration(labelText: '名稱', errorText: _nameError),
          ),
          TextField(
            key: const Key('template-edit-amount'),
            controller: _amount,
            keyboardType: TextInputType.numberWithOptions(
              decimal: currency.decimals > 0,
            ),
            decoration: InputDecoration(
              labelText: '金額',
              prefixText: '${currency.symbol} ',
              errorText: _amountError,
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(const _TemplateEdit.delete()),
          child: const Text('刪除'),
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
