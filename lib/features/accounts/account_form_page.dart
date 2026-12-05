import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/account_types.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../data/daos/accounts_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'account_groups_page.dart';

/// 帳戶表單關閉時回傳的結果，用來顯示提示訊息。
enum AccountFormResult { created, updated, archived, unarchived, deleted }

/// 新增或編輯帳戶。[initial] 為 null 時是新增。
class AccountFormPage extends ConsumerStatefulWidget {
  const AccountFormPage({super.key, this.initial});

  final AccountWithBalance? initial;

  @override
  ConsumerState<AccountFormPage> createState() => _AccountFormPageState();
}

class _AccountFormPageState extends ConsumerState<AccountFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _balanceController = TextEditingController();
  final _rateController = TextEditingController();
  int? _groupId;
  late String _currency;
  late bool _includeInTotal;
  bool _busy = false;

  /// 編輯時：這個帳戶是否已有紀錄（有的話不能改幣別）。
  bool _inUse = false;

  /// 帳號末碼或識別文字（階段 16），儲存時一起寫入。
  final _aliases = <String>[];

  Account? get _account => widget.initial?.account;
  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final account = _account;
    _groupId = account?.groupId;
    _currency = account?.currency ?? twd;
    _includeInTotal = account?.includeInTotal ?? true;
    _nameController.text = account?.name ?? '';
    _balanceController.text = account == null
        ? ''
        : plainAmount(account.initialBalance, account.currency);
    _rateController.text = account != null && account.isForeign
        ? formatRate(account.exchangeRate)
        : '';
    if (account != null) {
      final db = ref.read(databaseProvider);
      Future.wait([
        db.accountsDao.isInUse(account.id),
        db.recurringDao.usesAccount(account.id),
      ]).then((used) {
        if (mounted) setState(() => _inUse = used.any((u) => u));
      });
      db.accountAliasesDao.forAccount(account.id).then((aliases) {
        if (mounted) setState(() => _aliases.addAll(aliases));
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _rateController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = _account;
    final groups = ref.watch(accountGroupsProvider).value ?? const [];
    // 新增時預設選第一個群組。
    if (_groupId == null && groups.isNotEmpty) _groupId = groups.first.id;
    final currency = currencyOf(_currency);
    final isForeign = _currency != twd;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '編輯帳戶' : '新增帳戶'),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: '刪除帳戶',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : _confirmDelete,
            ),
        ],
      ),
      body: ReadableWidth(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                key: const Key('account-name'),
                controller: _nameController,
                autofocus: !_isEditing,
                maxLength: 30,
                decoration: const InputDecoration(
                  labelText: '帳戶名稱',
                  hintText: '例如：薪轉戶、悠遊卡、某某信用卡',
                  border: OutlineInputBorder(),
                ),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? '請輸入帳戶名稱' : null,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('群組', style: theme.textTheme.titleSmall),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () async {
                      final id = await showAccountGroupDialog(context, ref);
                      if (id != null && mounted) setState(() => _groupId = id);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('新增群組'),
                  ),
                ],
              ),
              Wrap(
                key: const Key('account-groups'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in groups)
                    ChoiceChip(
                      avatar: Icon(iconForAccountGroup(g.icon)),
                      label: Text(g.name),
                      selected: g.id == _groupId,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _groupId = g.id),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: const Key('account-currency'),
                initialValue: _currency,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: '幣別',
                  border: const OutlineInputBorder(),
                  helperText: _inUse ? '已有紀錄或固定收支的帳戶不能改幣別' : null,
                ),
                items: [
                  for (final c in currencies)
                    DropdownMenuItem(value: c.code, child: Text(c.label)),
                ],
                onChanged: _inUse
                    ? null
                    : (code) => setState(() => _currency = code!),
              ),
              if (isForeign) ...[
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('exchange-rate'),
                  controller: _rateController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(
                    labelText: '匯率：1 ${currency.code} 等於多少台幣',
                    hintText: '例如 0.21',
                    helperText: '自己填，用來換算總資產和統計；之後可以隨時修改',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (text) {
                    final rate = double.tryParse((text ?? '').trim());
                    return rate == null || rate <= 0 ? '請輸入大於 0 的匯率' : null;
                  },
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('initial-balance'),
                controller: _balanceController,
                keyboardType: TextInputType.numberWithOptions(
                  signed: true,
                  decimal: isForeign,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    isForeign
                        ? RegExp(r'^-?\d{0,9}(\.\d{0,2})?')
                        : RegExp(r'^-?\d{0,9}'),
                  ),
                ],
                decoration: InputDecoration(
                  labelText: '期初餘額',
                  prefixText: '${currency.symbol} ',
                  helperText:
                      '開始記帳時這個帳戶裡有多少錢，不填就是 0。'
                      '信用卡欠款等負債請輸入負數，例如 -5000',
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                ),
                validator: (text) {
                  final value = (text ?? '').trim();
                  if (value.isEmpty || value == '-') return null; // 不填 = 0
                  return parseAmount(value, _currency) == null
                      ? (isForeign ? '請輸入金額（最多兩位小數）' : '請輸入整數金額')
                      : null;
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('include-in-total'),
                contentPadding: EdgeInsets.zero,
                title: const Text('計入總資產'),
                subtitle: const Text('關掉的話，帳戶照常顯示餘額，但不算進淨資產、資產、負債'),
                value: _includeInTotal,
                onChanged: (v) => setState(() => _includeInTotal = v),
              ),
              const SizedBox(height: 8),
              Text('帳號或識別文字', style: theme.textTheme.titleSmall),
              Text(
                '例如帳號末 4 碼「1234」。截圖匯入時，AI 看到截圖上的帳號就知道是這個帳戶；'
                '匯入時選過的對應也會出現在這裡。',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Wrap(
                key: const Key('account-aliases'),
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final alias in _aliases)
                    InputChip(
                      label: Text(alias),
                      onDeleted: () => setState(() => _aliases.remove(alias)),
                      deleteButtonTooltipMessage: '移除「$alias」',
                    ),
                  ActionChip(
                    key: const Key('add-alias'),
                    avatar: const Icon(Icons.add),
                    label: const Text('新增'),
                    onPressed: _addAlias,
                  ),
                ],
              ),
              if (account != null) ...[
                const SizedBox(height: 8),
                // 金額放在標題下方、太長就縮小：外幣 9 位數加上放大字體時，
                // 放在 ListTile 的 trailing 會把整列擠爆。
                Text('目前餘額（期初餘額加上所有收支與轉帳）', style: theme.textTheme.bodyMedium),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    account.format(widget.initial!.balance),
                    key: const Key('current-balance'),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (account.isForeign)
                  Text(
                    '約 ${formatMoneyWithSign(widget.initial!.twdBalance)}（依目前的匯率）',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('儲存'),
              ),
              if (account != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _setArchived(!account.isArchived),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: Icon(
                    account.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                  ),
                  label: Text(account.isArchived ? '取消封存' : '封存帳戶'),
                ),
                const SizedBox(height: 8),
                Text(
                  account.isArchived
                      ? '取消封存後，這個帳戶會重新出現在記帳的選單裡。'
                      : '封存後，這個帳戶不會出現在記帳的選單裡，但舊紀錄和餘額都會保留。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addAlias() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新增帳號或識別文字'),
        content: TextField(
          key: const Key('alias-input'),
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(hintText: '例如 1234'),
          onSubmitted: (t) => Navigator.of(context).pop(t),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('新增'),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty || _aliases.contains(trimmed) || !mounted) return;
    setState(() => _aliases.add(trimmed));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final db = ref.read(databaseProvider);
    final dao = db.accountsDao;
    final balanceText = _balanceController.text.trim();
    final initialBalance = balanceText.isEmpty || balanceText == '-'
        ? 0
        : parseAmount(balanceText, _currency)!;
    final rate = _currency == twd
        ? 1.0
        : double.parse(_rateController.text.trim());

    await _run(() async {
      if (_isEditing) {
        await dao.updateAccount(
          _account!.id,
          name: _nameController.text,
          groupId: _groupId,
          initialBalance: initialBalance,
          currency: _currency,
          exchangeRate: rate,
          includeInTotal: _includeInTotal,
        );
        await db.accountAliasesDao.setForAccount(_account!.id, _aliases);
        return AccountFormResult.updated;
      }
      final id = await dao.createAccount(
        name: _nameController.text,
        groupId: _groupId,
        initialBalance: initialBalance,
        currency: _currency,
        exchangeRate: rate,
        includeInTotal: _includeInTotal,
      );
      await db.accountAliasesDao.setForAccount(id, _aliases);
      return AccountFormResult.created;
    });
  }

  Future<void> _setArchived(bool archived) async {
    await _run(() async {
      await ref
          .read(databaseProvider)
          .accountsDao
          .setArchived(_account!.id, archived);
      return archived
          ? AccountFormResult.archived
          : AccountFormResult.unarchived;
    });
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('刪除「${_account!.name}」？'),
        content: const Text('只有沒有任何紀錄的帳戶可以刪除。刪除後無法復原。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await ref.read(databaseProvider).accountsDao.deleteAccount(_account!.id);
      return AccountFormResult.deleted;
    });
  }

  /// 執行資料庫操作：期間停用按鈕；成功就關閉表單並回傳結果，
  /// 失敗（DAO 丟出的中文錯誤）就顯示在畫面下方，讓使用者修改後再試。
  Future<void> _run(Future<AccountFormResult> Function() action) async {
    setState(() => _busy = true);
    try {
      final result = await action();
      if (mounted) Navigator.of(context).pop(result);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    } on StateError catch (e) {
      _showError(e.message);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
