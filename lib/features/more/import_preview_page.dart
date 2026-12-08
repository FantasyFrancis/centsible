import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/account_types.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/import/import_parser.dart';
import '../../data/import/import_service.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'backup_providers.dart';
import 'import_page.dart';
import 'import_result_page.dart';

/// 匯入前的預覽：摘要、無法匯入的列、完全相同的紀錄、分類、帳戶。
class ImportPreviewPage extends ConsumerStatefulWidget {
  const ImportPreviewPage({
    super.key,
    required this.preview,
    required this.fileName,
  });

  final ImportPreview preview;
  final String fileName;

  @override
  ConsumerState<ImportPreviewPage> createState() => _ImportPreviewPageState();
}

class _ImportPreviewPageState extends ConsumerState<ImportPreviewPage> {
  final _groups = <String, int?>{};
  final _currencies = <String, String>{};
  final _include = <String, bool>{};
  final _rateControllers = <String, TextEditingController>{};
  final _balanceControllers = <String, TextEditingController>{};
  final _errors = <String, String>{};
  final _keep = <String, int>{};

  /// 「可能已經記過」裡勾回來、仍然要匯入的紀錄的指紋。
  final _importAnyway = <String>{};
  bool _running = false;

  /// 改了帳戶對應之後重新算出來的預覽（階段 16）。
  late ImportPreview _preview = widget.preview;
  bool _remapping = false;

  @override
  void initState() {
    super.initState();
    _syncAccounts();
  }

  /// 替預覽裡的每個帳戶準備輸入框；改了對應後多出來的帳戶也補上。
  void _syncAccounts() {
    for (final a in _preview.accounts) {
      if (_rateControllers.containsKey(a.name)) continue;
      _groups[a.name] = a.guessedGroup?.id;
      _currencies[a.name] = twd;
      _include[a.name] = true;
      _rateControllers[a.name] = TextEditingController();
      _balanceControllers[a.name] = TextEditingController();
    }
  }

  /// 目前預覽裡的帳戶名稱（改了對應後，有些名稱已經不在了）。
  Set<String> get _planNames => {for (final a in _preview.accounts) a.name};

  Future<void> _remap(String name, AccountTarget target) async {
    setState(() => _remapping = true);
    try {
      final preview = await ref
          .read(importServiceProvider)
          .preview(
            _preview.parsed,
            mapping: {..._preview.mapping, name: target},
          );
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _syncAccounts();
      });
    } finally {
      if (mounted) setState(() => _remapping = false);
    }
  }

  @override
  void dispose() {
    for (final c in [
      ..._balanceControllers.values,
      ..._rateControllers.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  ImportChoices get _choices => ImportChoices(
    accountGroups: {
      for (final MapEntry(:key, :value) in _groups.entries) key: ?value,
    },
    currencies: _currencies,
    rates: {
      for (final MapEntry(:key, :value) in _rateControllers.entries)
        key: ?double.tryParse(value.text.trim()),
    },
    includeInTotal: _include,
    balances: {
      for (final MapEntry(:key, :value) in _balanceControllers.entries)
        if (_planNames.contains(key))
          key: ?parseAmount(value.text, _currencyOf(key)),
    },
    duplicateKeep: _keep,
    skipKeys: {
      for (final key in _preview.possibleMatches.keys)
        if (!_importAnyway.contains(key)) key,
    },
  );

  /// 帳戶的幣別：既有的帳戶照它的設定，新帳戶照預覽頁的選擇。
  String _currencyOf(String name) {
    final plan = _preview.accounts.firstWhere((a) => a.name == name);
    return plan.existing?.currency ?? _currencies[name] ?? twd;
  }

  int get _selectedCount => _choices.selectedEntries(_preview).length;

  @override
  Widget build(BuildContext context) {
    final count = _selectedCount;
    return Scaffold(
      appBar: AppBar(title: const Text('匯入預覽')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _Summary(preview: _preview, fileName: widget.fileName),
            if (_preview.parsed.problems.isNotEmpty) _problems(),
            if (_preview.unknownAccounts.isNotEmpty) ..._mappingSection(),
            if (_preview.possibleMatches.isNotEmpty) ..._possibleMatches(),
            if (_preview.duplicates.isNotEmpty) ..._duplicates(),
            ..._categories(),
            ..._accounts(),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const Key('import-run'),
            onPressed: _running || _remapping || count == 0 ? null : _run,
            child: Text('匯入 ${formatMoney(count)} 筆'),
          ),
        ),
      ),
    );
  }

  List<Widget> _mappingSection() {
    final accounts = ref.watch(allAccountsProvider).value ?? const <Account>[];
    return [
      const Divider(),
      _SectionTitle('帳戶對應（${_preview.unknownAccounts.length}）'),
      const _Hint(
        '這些帳戶名稱和你現有的帳戶都不一樣，常見的是截圖上的帳號。'
        '是你自己的帳戶，就選要併入哪一個；轉給別人的（例如房租）選「不是我的帳戶」，'
        '轉出會記成支出、轉進來記成收入。你的選擇會記住，下次自動對應。',
      ),
      for (final u in _preview.unknownAccounts) _mappingTile(u, accounts),
    ];
  }

  Widget _mappingTile(UnknownAccount u, List<Account> accounts) {
    final theme = Theme.of(context);
    final current = _preview.mapping[u.name] ?? AccountTarget.newAccount;
    final match = u.match;
    final auto = match != null && match.target == current
        ? switch (match.reason) {
            MatchReason.remembered => '依之前的選擇自動對應',
            MatchReason.accountNumber => '依帳號末碼 ${match.alias} 自動對應',
          }
        : null;
    return Card(
      key: ValueKey('map-${u.name}'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(u.name, style: theme.textTheme.titleMedium),
            Text(
              ['${formatMoney(u.entryCount)} 筆紀錄', ?auto].join('・'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<AccountTarget>(
              key: ValueKey('map-target-${u.name}'),
              initialValue: current,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '這是', isDense: true),
              items: [
                const DropdownMenuItem(
                  value: AccountTarget.newAccount,
                  child: Text('新的帳戶（新建）'),
                ),
                if (u.canBeNotMine)
                  const DropdownMenuItem(
                    value: AccountTarget.notMine,
                    child: Text('不是我的帳戶（記成支出、收入）'),
                  ),
                for (final a in accounts)
                  DropdownMenuItem(
                    value: AccountTarget.existing(a.id),
                    child: Text(
                      '我的「${a.name}」${a.isArchived ? '（已封存）' : ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _remapping
                  ? null
                  : (target) {
                      if (target != null && target != current) {
                        _remap(u.name, target);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Widget _problems() {
    final problems = _preview.parsed.problems;
    return ExpansionTile(
      key: const Key('import-problems'),
      leading: Icon(
        Icons.error_outline,
        color: Theme.of(context).colorScheme.error,
      ),
      title: Text('無法匯入的列（${problems.length}）'),
      subtitle: const Text('這些列不會匯入，點開看原因'),
      children: [
        for (final p in problems)
          ListTile(
            dense: true,
            title: Text('第 ${p.rows.join('、')} 列'),
            subtitle: Text(p.reason),
          ),
      ],
    );
  }

  List<Widget> _possibleMatches() {
    final matches = _preview.possibleMatches;
    final entries = [
      for (final e in _preview.entries)
        if (matches.containsKey(e.key)) e,
    ];
    return [
      const Divider(),
      _SectionTitle('可能已經記過（${entries.length} 筆）'),
      const _Hint(
        '這些紀錄和你現有的紀錄同一天、同帳戶、同金額，可能已經手動記過了，預設不匯入。'
        '如果確定是另一筆，勾起來就會匯入。',
      ),
      for (final e in entries) _matchTile(e, matches[e.key]!),
    ];
  }

  Widget _matchTile(ImportEntry e, PossibleMatch match) {
    final theme = Theme.of(context);
    final what = e.type == TransactionType.transfer
        ? '轉帳 ${e.account} → ${e.toAccount}'
        : [e.category, ?e.subcategory].join('・');
    final old = match.existing;
    final oldWhat = [
      ?match.categoryName,
      if (old.note.isNotEmpty) old.note,
    ].join('・');
    return CheckboxListTile(
      key: ValueKey('match-${e.key}'),
      controlAffinity: ListTileControlAffinity.leading,
      value: _importAnyway.contains(e.key),
      onChanged: (v) => setState(() {
        if (v == true) {
          _importAnyway.add(e.key);
        } else {
          _importAnyway.remove(e.key);
        }
      }),
      title: Text('${e.date}　$what　\$${formatMoney(e.amount)}'),
      subtitle: Text(
        [
          if (e.note.isNotEmpty) '匯入：${e.note}',
          '現有：${oldWhat.isEmpty ? '（沒有備註）' : oldWhat}',
        ].join('\n'),
        style: theme.textTheme.bodySmall,
      ),
    );
  }

  List<Widget> _duplicates() {
    final groups = _preview.duplicates;
    return [
      const Divider(),
      _SectionTitle('完全相同的紀錄（${groups.length} 組）'),
      const _Hint(
        '這些紀錄的日期、分類、帳戶、金額、備註都一模一樣。'
        '如果真的發生了好幾次（例如同一天下了兩張一樣的訂單），維持全部匯入就好；'
        '如果是記重複了，可以減少要匯入的筆數。',
      ),
      for (final group in groups) _duplicateTile(group),
    ];
  }

  Widget _duplicateTile(List<ImportEntry> group) {
    final e = group.first;
    final key = e.contentKey;
    final keep = _keep[key] ?? group.length;
    final what = e.type == TransactionType.transfer
        ? '轉帳 ${e.account} → ${e.toAccount}'
        : [e.category, ?e.subcategory].join('・');
    // 按鈕放在文字下方，不放在右側：窄螢幕、大字體時右側放不下。
    return Padding(
      key: ValueKey('dup-$key'),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${e.date}　$what　\$${formatMoney(e.amount)}'),
          Text(
            [
              if (e.type != TransactionType.transfer) e.account,
              if (e.note.isNotEmpty) e.note,
            ].join('・'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('匯入 $keep 筆（共 ${group.length} 筆）'),
              IconButton(
                tooltip: '少匯入一筆',
                onPressed: keep > 1
                    ? () => setState(() => _keep[key] = keep - 1)
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              IconButton(
                tooltip: '多匯入一筆',
                onPressed: keep < group.length
                    ? () => setState(() => _keep[key] = keep + 1)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _categories() {
    final cats = _preview.newCategories;
    final subs = _preview.newSubcategories;
    String typeLabel(CategoryType t) => t == CategoryType.income ? '收入' : '支出';
    return [
      const Divider(),
      const _SectionTitle('分類'),
      if (cats.isEmpty && subs.isEmpty)
        const _Hint('所有分類和子分類都對應到現有的，不會新建。')
      else ...[
        const _Hint('名稱相同的分類會直接沿用，下面這些會新建（之後可以在分類管理修改圖示、顏色）：'),
        for (final (type, name) in cats)
          ListTile(
            dense: true,
            leading: const Icon(Icons.add),
            title: Text(name),
            subtitle: Text('新的${typeLabel(type)}分類'),
          ),
        for (final (type, cat, sub) in subs)
          ListTile(
            dense: true,
            leading: const Icon(Icons.add),
            title: Text('$cat・$sub'),
            subtitle: Text('新的子分類（${typeLabel(type)}）'),
          ),
      ],
    ];
  }

  List<Widget> _accounts() {
    return [
      const Divider(),
      _SectionTitle('帳戶（${_preview.accounts.length}）'),
      const _Hint(
        '新帳戶可以選群組、幣別、是否計入總資產。外幣帳戶會用原始檔裡的外幣金額，'
        '匯率自己填。\n'
        '目前餘額：填這個帳戶在原本 App 裡「現在」的餘額（帳戶的幣別），'
        '「上帳了」會反推期初餘額，兩邊的餘額就會一致。信用卡欠款填負數。'
        '不知道可以不填（期初餘額當作 0），之後也能在帳戶頁修改。',
      ),
      for (final a in _preview.accounts) _accountCard(a),
    ];
  }

  Widget _accountCard(AccountPlan a) {
    final theme = Theme.of(context);
    final existing = a.existing;
    final isNew = existing == null;
    final groups = ref.watch(accountGroupsProvider).value ?? const [];
    final currency = currencyOf(_currencyOf(a.name));
    final existingGroup = groups
        .where((g) => g.id == existing?.groupId)
        .firstOrNull;
    return Card(
      key: ValueKey('account-${a.name}'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(a.name, style: theme.textTheme.titleMedium),
                Text(
                  isNew ? '新建' : '併入現有的帳戶',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            Text(
              '${formatMoney(a.entryCount)} 筆紀錄，合計約 ${formatMoneyWithSign(a.netChange)}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (isNew) ...[
              DropdownButtonFormField<int>(
                key: ValueKey('group-${a.name}'),
                initialValue: _groups[a.name],
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '群組',
                  isDense: true,
                ),
                items: [
                  for (final g in groups)
                    DropdownMenuItem(
                      value: g.id,
                      child: Row(
                        children: [
                          Icon(iconForAccountGroup(g.icon), size: 18),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              g.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (id) => setState(() => _groups[a.name] = id),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey('currency-${a.name}'),
                initialValue: _currencies[a.name],
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '幣別',
                  isDense: true,
                ),
                items: [
                  for (final c in currencies)
                    DropdownMenuItem(value: c.code, child: Text(c.label)),
                ],
                onChanged: (code) =>
                    setState(() => _currencies[a.name] = code!),
              ),
              if (currency.code != twd) ...[
                const SizedBox(height: 8),
                TextField(
                  key: ValueKey('rate-${a.name}'),
                  controller: _rateControllers[a.name],
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(
                    labelText: '匯率：1 ${currency.code} 等於多少台幣',
                    isDense: true,
                    errorText: _errors['rate-${a.name}'],
                  ),
                  onChanged: (_) {
                    if (_errors.remove('rate-${a.name}') != null) {
                      setState(() {});
                    }
                  },
                ),
              ],
              SwitchListTile(
                key: ValueKey('include-${a.name}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('計入總資產'),
                value: _include[a.name] ?? true,
                onChanged: (v) => setState(() => _include[a.name] = v),
              ),
            ] else
              Text(
                [
                  '群組：${existingGroup?.name ?? '未分組'}',
                  if (existing.isForeign) '幣別：${existing.currency}',
                  if (!existing.includeInTotal) '不計入總資產',
                ].join('・'),
              ),
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('balance-${a.name}'),
              controller: _balanceControllers[a.name],
              keyboardType: TextInputType.numberWithOptions(
                signed: true,
                decimal: currency.decimals > 0,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[-0-9,.]')),
              ],
              decoration: InputDecoration(
                labelText: '目前餘額（可不填）',
                prefixText: '${currency.symbol} ',
                isDense: true,
                errorText: _errors['balance-${a.name}'],
              ),
              onChanged: (_) {
                if (_errors.remove('balance-${a.name}') != null) {
                  setState(() {});
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  bool _validate() {
    _errors.clear();
    for (final MapEntry(:key, :value) in _balanceControllers.entries) {
      if (!_planNames.contains(key)) continue;
      final t = value.text.trim();
      final code = _currencyOf(key);
      if (t.isNotEmpty && parseAmount(t, code) == null) {
        _errors['balance-$key'] = code == twd
            ? '請輸入整數，例如 12000 或 -3500'
            : '請輸入金額，最多兩位小數';
      }
    }
    for (final a in _preview.accounts) {
      if (a.existing != null || _currencies[a.name] == twd) continue;
      final rate = double.tryParse(_rateControllers[a.name]!.text.trim());
      if (rate == null || rate <= 0) {
        _errors['rate-${a.name}'] = '請輸入大於 0 的匯率';
      }
    }
    setState(() {});
    return _errors.isEmpty;
  }

  Future<void> _run() async {
    if (!_validate()) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('有帳戶的匯率或目前餘額格式不對')));
      return;
    }
    final choices = _choices;
    final entries = choices.selectedEntries(_preview);
    final used = {
      for (final e in entries) ...[e.account, ?e.toAccount],
    };
    final newAccounts = _preview.accounts
        .where((a) => a.existing == null && used.contains(a.name))
        .length;
    final newCategories = _preview.newCategories.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('匯入 ${formatMoney(entries.length)} 筆紀錄？'),
        content: Text(
          [
            if (newAccounts > 0) '會新建 $newAccounts 個帳戶。',
            if (newCategories > 0) '會新建 $newCategories 個分類。',
            '匯入後，如果發現有問題，可以在「匯入紀錄」頁撤銷這次匯入。',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('匯入'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _running = true);
    try {
      final result = await ref
          .read(importServiceProvider)
          .run(
            _preview,
            choices: choices,
            fileName: widget.fileName,
            now: ref.read(nowProvider)(),
          );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => ImportResultPage(result: result)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _running = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('匯入失敗，資料沒有變動：$e')));
    }
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.preview, required this.fileName});

  final ImportPreview preview;
  final String fileName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parsed = preview.parsed;
    final entries = preview.entries;
    final lines = [
      '格式：${importSourceLabel(parsed.source)}',
      if (entries.isEmpty)
        '沒有要匯入的紀錄'
      else
        '期間：${entries.first.date} ～ ${entries.last.date}',
      '支出 ${formatMoney(preview.count(TransactionType.expense))} 筆、'
          '收入 ${formatMoney(preview.count(TransactionType.income))} 筆、'
          '轉帳 ${formatMoney(preview.count(TransactionType.transfer))} 筆',
      if (preview.skippedByMapping > 0)
        '轉出、轉入對應到同一個帳戶，或兩邊都不是你的帳戶：'
            '${formatMoney(preview.skippedByMapping)} 筆不匯入',
      if (preview.alreadyImported > 0)
        '之前已經匯入過 ${formatMoney(preview.alreadyImported)} 筆，這次略過',
      if (parsed.zeroFeeRows > 0)
        '轉帳的 0 元手續費 ${formatMoney(parsed.zeroFeeRows)} 列，不用匯入',
      if (parsed.convertedRows > 0)
        '外幣 ${parsed.convertedRows} 列：帳戶設成外幣就用原始金額，否則用換算後的台幣',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fileName, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final line in lines) Text(line),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}
