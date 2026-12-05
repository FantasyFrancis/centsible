import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/account_types.dart';
import '../../data/daos/accounts_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';

/// 管理帳戶群組：新增、改名與圖示、拖拉排序、刪除；調整群組裡帳戶的順序。
class AccountGroupsPage extends ConsumerStatefulWidget {
  const AccountGroupsPage({super.key});

  @override
  ConsumerState<AccountGroupsPage> createState() => _AccountGroupsPageState();
}

class _AccountGroupsPageState extends ConsumerState<AccountGroupsPage> {
  /// 拖拉後、資料庫送回新順序之前的暫存順序（和分類管理頁同樣的做法）。
  List<AccountGroup>? _pendingOrder;

  @override
  Widget build(BuildContext context) {
    ref.listen(accountGroupsProvider, (_, next) {
      if (next.hasValue && _pendingOrder != null) {
        setState(() => _pendingOrder = null);
      }
    });
    final accounts = ref.watch(accountBalancesProvider).value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('帳戶群組')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-account-group',
        tooltip: '新增群組',
        onPressed: () => showAccountGroupDialog(context, ref),
        child: const Icon(Icons.add),
      ),
      body: ReadableWidth(
        child: ref
            .watch(accountGroupsProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text('讀取失敗：$error')),
              data: (groups) {
                final items = _pendingOrder ?? groups;
                return ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(bottom: 88),
                  header: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      '帳戶頁依群組分類顯示。拖拉右側的把手調整群組的順序，'
                      '點群組可以改名、換圖示、調整裡面帳戶的順序。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  itemCount: items.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      _reorder(items, oldIndex, newIndex),
                  itemBuilder: (context, index) {
                    final group = items[index];
                    final count = accounts
                        .where((a) => a.account.groupId == group.id)
                        .length;
                    return ListTile(
                      key: ValueKey(group.id),
                      leading: Icon(iconForAccountGroup(group.icon)),
                      title: Text(group.name),
                      subtitle: Text('$count 個帳戶'),
                      trailing: ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                      onTap: () => _showActions(group, accounts),
                    );
                  },
                );
              },
            ),
      ),
    );
  }

  Future<void> _reorder(
    List<AccountGroup> items,
    int oldIndex,
    int newIndex,
  ) async {
    final reordered = [...items];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _pendingOrder = reordered);
    try {
      await ref.read(databaseProvider).accountGroupsDao.reorder([
        for (final g in reordered) g.id,
      ]);
    } catch (_) {
      if (mounted) setState(() => _pendingOrder = null);
      rethrow;
    }
  }

  Future<void> _showActions(
    AccountGroup group,
    List<AccountWithBalance> accounts,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(group.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('改名、換圖示'),
              onTap: () => Navigator.of(context).pop('edit'),
            ),
            ListTile(
              leading: const Icon(Icons.swap_vert),
              title: const Text('調整帳戶順序'),
              subtitle: const Text('帳戶頁選「自訂順序」時照這個順序'),
              onTap: () => Navigator.of(context).pop('order'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('刪除'),
              subtitle: const Text('只有沒有帳戶的群組可以刪除'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'edit':
        await showAccountGroupDialog(context, ref, group: group);
      case 'order':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _GroupAccountsOrderPage(group: group),
          ),
        );
      case 'delete':
        try {
          await ref
              .read(databaseProvider)
              .accountGroupsDao
              .deleteGroup(group.id);
          _snack('已刪除群組');
        } on StateError catch (e) {
          _snack(e.message);
        }
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 新增（[group] 是 null）或編輯群組的對話框。成功回傳群組的 id。
Future<int?> showAccountGroupDialog(
  BuildContext context,
  WidgetRef ref, {
  AccountGroup? group,
}) {
  return showDialog<int>(
    context: context,
    builder: (_) => _GroupDialog(group: group, ref: ref),
  );
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({required this.group, required this.ref});

  final AccountGroup? group;
  final WidgetRef ref;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final _controller = TextEditingController(text: widget.group?.name);
  late String _icon = widget.group?.icon ?? 'stored';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    final dao = widget.ref.read(databaseProvider).accountGroupsDao;
    try {
      final group = widget.group;
      final int id;
      if (group == null) {
        id = await dao.createGroup(name: _controller.text, icon: _icon);
      } else {
        await dao.updateGroup(group.id, name: _controller.text, icon: _icon);
        id = group.id;
      }
      if (mounted) Navigator.of(context).pop(id);
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _error = '${e.message}';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.group == null ? '新增群組' : '編輯群組'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('group-name'),
            controller: _controller,
            autofocus: widget.group == null,
            maxLength: 20,
            decoration: InputDecoration(
              labelText: '名稱',
              hintText: '例如：儲值卡、電子支付',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          const Text('圖示'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: name, value: icon)
                  in accountGroupIcons.entries)
                ChoiceChip(
                  key: ValueKey('group-icon-$name'),
                  label: Icon(icon, size: 20),
                  selected: name == _icon,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _icon = name),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _saving ? null : _submit,
          child: const Text('儲存'),
        ),
      ],
    );
  }
}

/// 拖拉調整某個群組裡帳戶的順序（包含已封存的）。
class _GroupAccountsOrderPage extends ConsumerStatefulWidget {
  const _GroupAccountsOrderPage({required this.group});

  final AccountGroup group;

  @override
  ConsumerState<_GroupAccountsOrderPage> createState() =>
      _GroupAccountsOrderPageState();
}

class _GroupAccountsOrderPageState
    extends ConsumerState<_GroupAccountsOrderPage> {
  List<Account>? _pendingOrder;

  @override
  Widget build(BuildContext context) {
    ref.listen(accountBalancesProvider, (_, next) {
      if (next.hasValue && _pendingOrder != null) {
        setState(() => _pendingOrder = null);
      }
    });
    final accounts = [
      for (final a
          in ref.watch(accountBalancesProvider).value ??
              const <AccountWithBalance>[])
        if (a.account.groupId == widget.group.id) a.account,
    ];
    final items = _pendingOrder ?? accounts;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.group.name}的帳戶順序')),
      body: ReadableWidth(
        child: items.isEmpty
            ? const Center(child: Text('這個群組還沒有帳戶'))
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorderItem: (oldIndex, newIndex) async {
                  final reordered = [...items];
                  reordered.insert(newIndex, reordered.removeAt(oldIndex));
                  setState(() => _pendingOrder = reordered);
                  await ref.read(databaseProvider).accountsDao.reorder([
                    for (final a in reordered) a.id,
                  ]);
                },
                itemBuilder: (context, index) {
                  final account = items[index];
                  return ListTile(
                    key: ValueKey(account.id),
                    title: Text(account.name),
                    subtitle: account.isArchived ? const Text('已封存') : null,
                    trailing: ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
