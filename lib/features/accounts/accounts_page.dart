import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/account_types.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../data/daos/accounts_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../records/amount_text.dart';
import '../records/records_page.dart';
import 'account_detail_page.dart';
import 'account_form_page.dart';
import 'account_groups_page.dart';
import 'account_view_settings.dart';

/// 帳戶頁：淨資產（資產、負債）、依群組排列的帳戶、已封存的帳戶。
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balances = ref.watch(accountBalancesProvider);
    final groups = ref.watch(accountGroupsProvider);
    final settings =
        ref.watch(accountViewSettingsProvider).value ??
        const AccountViewSettings();
    final notifier = ref.read(accountViewSettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('帳戶'),
        actions: [
          IconButton(
            tooltip: settings.hideAmounts ? '顯示金額' : '隱藏金額',
            icon: Icon(
              settings.hideAmounts
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: notifier.toggleHideAmounts,
          ),
          IconButton(
            tooltip: '轉帳',
            icon: const Icon(Icons.swap_horiz),
            onPressed: () => openTransactionForm(
              context,
              initialType: TransactionType.transfer,
            ),
          ),
          PopupMenuButton<Object>(
            tooltip: '排列方式與群組',
            icon: const Icon(Icons.sort),
            onSelected: (value) {
              if (value is AccountSort) {
                notifier.setSort(value);
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AccountGroupsPage()),
                );
              }
            },
            itemBuilder: (context) => [
              for (final sort in AccountSort.values)
                CheckedPopupMenuItem<Object>(
                  value: sort,
                  checked: sort == settings.sort,
                  child: Text(sort.label),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem<Object>(
                value: 'groups',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_outlined),
                  title: Text('管理群組'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: ReadableWidth(
        child: switch ((balances, groups)) {
          (AsyncData(value: final items), AsyncData(value: final groups)) =>
            _AccountList(items: items, groups: groups, settings: settings),
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) => Center(child: Text('讀取失敗：$error')),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

/// 開啟帳戶表單，關閉後依結果顯示提示。回傳表單的結果（帳戶明細頁要知道帳戶是否被刪除）。
Future<AccountFormResult?> openAccountForm(
  BuildContext context, {
  AccountWithBalance? initial,
}) async {
  final result = await Navigator.of(context).push<AccountFormResult>(
    MaterialPageRoute(builder: (_) => AccountFormPage(initial: initial)),
  );
  if (result == null || !context.mounted) return result;
  final message = switch (result) {
    AccountFormResult.created => '已新增帳戶',
    AccountFormResult.updated => '已更新帳戶',
    AccountFormResult.archived => '已封存帳戶',
    AccountFormResult.unarchived => '已取消封存',
    AccountFormResult.deleted => '已刪除帳戶',
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  return result;
}

/// 資產、負債、淨資產：只算「計入總資產」的帳戶（包含已封存的：
/// 封存只是不再記帳，裡面如果還有錢，仍然是你的資產）。
/// 外幣帳戶依帳戶的匯率換算成台幣。
({int assets, int liabilities, int net}) netWorthOf(
  Iterable<AccountWithBalance> items,
) {
  var assets = 0;
  var liabilities = 0;
  for (final item in items) {
    if (!item.account.includeInTotal) continue;
    final value = item.twdBalance;
    if (value > 0) {
      assets += value;
    } else {
      liabilities += value;
    }
  }
  return (assets: assets, liabilities: liabilities, net: assets + liabilities);
}

/// 依排列方式排序（同一個群組內）。自訂順序就是資料庫查出來的順序。
List<AccountWithBalance> sortAccounts(
  List<AccountWithBalance> items,
  AccountSort sort,
) {
  final indexed = items.indexed.toList();
  int byIndex((int, AccountWithBalance) a, (int, AccountWithBalance) b) =>
      a.$1.compareTo(b.$1);
  switch (sort) {
    case AccountSort.custom:
      return items;
    case AccountSort.name:
      indexed.sort((a, b) {
        final c = a.$2.account.name.toLowerCase().compareTo(
          b.$2.account.name.toLowerCase(),
        );
        return c != 0 ? c : byIndex(a, b);
      });
    case AccountSort.balance:
      indexed.sort((a, b) {
        final c = b.$2.twdBalance.compareTo(a.$2.twdBalance);
        return c != 0 ? c : byIndex(a, b);
      });
  }
  return [for (final (_, item) in indexed) item];
}

class _AccountList extends StatefulWidget {
  const _AccountList({
    required this.items,
    required this.groups,
    required this.settings,
  });

  final List<AccountWithBalance> items;
  final List<AccountGroup> groups;
  final AccountViewSettings settings;

  @override
  State<_AccountList> createState() => _AccountListState();
}

class _AccountListState extends State<_AccountList> {
  /// 收合的群組（只在這次開啟 App 期間記得）。
  final _collapsed = <int?>{};

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final hide = widget.settings.hideAmounts;
    final active = [
      for (final item in items)
        if (!item.account.isArchived) item,
    ];
    final archived = [
      for (final item in items)
        if (item.account.isArchived) item,
    ];

    // 群組依順序；找不到群組的帳戶（理論上不會有）放在最後的「未分組」。
    final sections = <(AccountGroup?, List<AccountWithBalance>)>[
      for (final g in widget.groups)
        (
          g,
          [
            for (final i in active)
              if (i.account.groupId == g.id) i,
          ],
        ),
      (
        null,
        [
          for (final i in active)
            if (!widget.groups.any((g) => g.id == i.account.groupId)) i,
        ],
      ),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 88), // 留空間給新增按鈕
      children: [
        _NetWorthCard(totals: netWorthOf(items), hide: hide),
        for (final (group, accounts) in sections)
          if (accounts.isNotEmpty) ...[
            _GroupHeader(
              group: group,
              subtotal: netWorthOf(accounts).net,
              hide: hide,
              collapsed: _collapsed.contains(group?.id),
              onTap: () => setState(() {
                if (!_collapsed.remove(group?.id)) _collapsed.add(group?.id);
              }),
            ),
            if (!_collapsed.contains(group?.id))
              for (final item in sortAccounts(accounts, widget.settings.sort))
                _AccountTile(item: item, group: group, hide: hide),
          ],
        if (archived.isNotEmpty)
          ExpansionTile(
            title: Text('已封存（${archived.length}）'),
            children: [
              for (final item in sortAccounts(archived, widget.settings.sort))
                _AccountTile(
                  item: item,
                  group: widget.groups
                      .where((g) => g.id == item.account.groupId)
                      .firstOrNull,
                  hide: hide,
                ),
            ],
          ),
      ],
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({required this.totals, required this.hide});

  final ({int assets, int liabilities, int net}) totals;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String money(int v) => hide ? hiddenAmount : formatMoneyWithSign(v);
    const tabular = [FontFeature.tabularFigures()];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text('淨資產', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(totals.net),
                key: const Key('net-worth'),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: totals.net < 0 && !hide
                      ? AmountColors.expenseOf(context)
                      : null,
                  fontFeatures: tabular,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 24,
              children: [
                Text(
                  '資產 ${money(totals.assets)}',
                  key: const Key('assets'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: tabular,
                  ),
                ),
                Text(
                  '負債 ${money(totals.liabilities)}',
                  key: const Key('liabilities'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: totals.liabilities < 0 && !hide
                        ? AmountColors.expenseOf(context)
                        : null,
                    fontFeatures: tabular,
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

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.group,
    required this.subtotal,
    required this.hide,
    required this.collapsed,
    required this.onTap,
  });

  final AccountGroup? group;
  final int subtotal;
  final bool hide;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = group?.name ?? '未分組';
    return Semantics(
      header: true,
      button: true,
      label: '$name，${collapsed ? '已收合' : '已展開'}',
      excludeSemantics: false,
      child: InkWell(
        key: ValueKey('group-$name'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Icon(
                collapsed ? Icons.chevron_right : Icons.expand_more,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              // Align 撐滿再靠右（見 records_widgets.dart 的 DayHeader）。
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      hide ? hiddenAmount : formatMoneyWithSign(subtotal),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: subtotal < 0 && !hide
                            ? AmountColors.expenseOf(context)
                            : theme.colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.item,
    required this.group,
    required this.hide,
  });

  final AccountWithBalance item;
  final AccountGroup? group;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final account = item.account;
    final theme = Theme.of(context);
    final notes = [
      if (!account.includeInTotal) '不計入總資產',
      if (account.isForeign)
        '1 ${account.currency} = ${formatRate(account.exchangeRate)} 台幣',
    ];
    return ListTile(
      leading: CircleAvatar(child: Icon(iconForAccountGroup(group?.icon))),
      title: Text(account.name),
      subtitle: notes.isEmpty ? null : Text(notes.join('・')),
      // 和明細的金額一樣：最多佔 160 寬，超過就縮小（見 EntryTile）。
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                hide ? hiddenAmount : account.format(item.balance),
                style: theme.textTheme.titleMedium?.copyWith(
                  // 餘額是負的（例如信用卡欠款）用紅色提醒。
                  color: item.balance < 0 && !hide
                      ? AmountColors.expenseOf(context)
                      : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (account.isForeign && !hide)
                Text(
                  '約 ${formatMoneyWithSign(item.twdBalance)}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
      // 點帳戶看明細（階段 16）；編輯帳戶在明細頁右上角。
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AccountDetailPage(accountId: account.id),
        ),
      ),
    );
  }
}
