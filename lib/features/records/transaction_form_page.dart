import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../categories/categories_page.dart';
import '../categories/subcategory_name_dialog.dart';
import '../../data/daos/recurring_dao.dart';
import '../common/adaptive.dart';
import '../recurring/recurring_seed.dart';
import '../recurring/schedule_fields.dart';

/// 表單關閉時回傳給上一頁的結果，用來顯示提示訊息。
enum FormResult { created, updated, deleted }

/// 新增或編輯一筆紀錄。[initial] 為 null 時是新增。
///
/// 也用來新增、編輯固定收支（[TransactionFormPage.recurring]）：
/// 類型、金額、分類、帳戶、備註這些欄位和紀錄完全一樣，
/// 只是「日期」換成名稱、頻率、期間。共用同一個表單，兩邊的欄位不會越改越不一樣。
class TransactionFormPage extends ConsumerStatefulWidget {
  const TransactionFormPage({
    super.key,
    this.initial,
    this.initialDate,
    this.initialType = TransactionType.expense,
  }) : recurring = false,
       rule = null,
       seed = null;

  /// 新增（[rule] 是 null）或編輯固定收支。新增時可以用 [seed] 預先帶入欄位。
  const TransactionFormPage.recurring({super.key, this.rule, this.seed})
    : recurring = true,
      initial = null,
      initialDate = null,
      initialType = TransactionType.expense;

  final TransactionDetails? initial;

  /// 固定收支模式。
  final bool recurring;

  /// 編輯中的固定收支。
  final RecurringRule? rule;

  /// 新增固定收支時預先帶入的欄位。
  final RecurringSeed? seed;

  /// 新增時預設的類型，例如帳戶頁的「轉帳」按鈕會帶入轉帳。
  final TransactionType initialType;

  /// 新增時預設的日期。
  final DateTime? initialDate;

  @override
  ConsumerState<TransactionFormPage> createState() =>
      _TransactionFormPageState();
}

class _TransactionFormPageState extends ConsumerState<TransactionFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  /// 不同幣別的帳戶之間轉帳時，轉入帳戶收到的金額。
  final _toAmountController = TextEditingController();
  final _noteController = TextEditingController();

  /// 固定收支的名稱。
  final _nameController = TextEditingController();

  /// 固定收支的頻率與期間。
  late ScheduleDraft _schedule;

  late TransactionType _type;
  late DateTime _date;
  int? _accountId;
  int? _toAccountId;

  /// 支出、收入各記一個選擇，切換類型再切回來時不會遺失。
  final Map<TransactionType, int?> _categoryIds = {};

  /// 子分類同樣依類型各記一個；null 代表不指定。換主分類時清掉。
  final Map<TransactionType, int?> _subcategoryIds = {};

  bool _showCategoryError = false;
  bool _saving = false;

  bool get _isEditing =>
      widget.recurring ? widget.rule != null : widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      final entry = initial.entry;
      _type = entry.type;
      _date = parseDateKey(entry.occurredOn);
      _amountController.text = plainAmount(
        entry.amount,
        initial.account.currency,
      );
      if (entry.toAmount != null && initial.toAccount != null) {
        _toAmountController.text = plainAmount(
          entry.toAmount!,
          initial.toAccount!.currency,
        );
      }
      _noteController.text = entry.note;
      _accountId = entry.accountId;
      _toAccountId = entry.toAccountId;
      _categoryIds[entry.type] = entry.categoryId;
      _subcategoryIds[entry.type] = entry.subcategoryId;
    } else if (widget.recurring) {
      _initRecurring();
    } else {
      _type = widget.initialType;
      _date = widget.initialDate ?? ref.read(todayProvider);
    }
  }

  void _initRecurring() {
    final today = ref.read(todayProvider);
    _date = today;
    final rule = widget.rule;
    if (rule != null) {
      _type = rule.type;
      _nameController.text = rule.name;
      _noteController.text = rule.note;
      _accountId = rule.accountId;
      _toAccountId = rule.toAccountId;
      _categoryIds[rule.type] = rule.categoryId;
      _subcategoryIds[rule.type] = rule.subcategoryId;
      _schedule = ScheduleDraft(
        unit: rule.unit,
        interval: rule.interval,
        day: rule.day,
        month: rule.month,
        start: parseDateKey(rule.startDate),
        end: rule.endDate == null ? null : parseDateKey(rule.endDate!),
        endMode: rule.totalCount != null
            ? EndMode.count
            : rule.endDate != null
            ? EndMode.date
            : EndMode.none,
        totalCount: rule.totalCount,
        paidBefore: rule.paidBefore,
        confirmFirst: rule.confirmFirst,
      );
      // 金額要等帳戶載入才知道幣別，見 _fillRecurringAmounts。
      return;
    }
    final seed = widget.seed;
    _type = seed?.type ?? TransactionType.expense;
    if (seed != null) {
      _nameController.text = seed.name;
      _noteController.text = seed.note;
      _accountId = seed.accountId;
      _toAccountId = seed.toAccountId;
      _categoryIds[seed.type] = seed.categoryId;
      _subcategoryIds[seed.type] = seed.subcategoryId;
    }
    _schedule = ScheduleDraft(
      day: seed?.day ?? today.day,
      start: today,
      confirmFirst: seed?.confirmFirst ?? false,
    );
  }

  /// 固定收支的金額（帳戶的單位）在帳戶載入後才能轉成輸入框的文字。只做一次。
  bool _amountsFilled = false;
  void _fillRecurringAmounts(List<Account> accounts) {
    if (_amountsFilled || !widget.recurring) return;
    _amountsFilled = true;
    final amount = widget.rule?.amount ?? widget.seed?.amount;
    final toAmount = widget.rule?.toAmount ?? widget.seed?.toAmount;
    if (amount != null) {
      _amountController.text = plainAmount(
        amount,
        _currencyOf(accounts, _accountId).code,
      );
    }
    if (toAmount != null) {
      _toAmountController.text = plainAmount(
        toAmount,
        _currencyOf(accounts, _toAccountId).code,
      );
    }
  }

  @override
  void dispose() {
    // TextEditingController 用完要釋放，否則會佔用記憶體。
    _amountController.dispose();
    _toAmountController.dispose();
    _noteController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(allAccountsProvider);
    final categoriesAsync = _type == TransactionType.transfer
        ? const AsyncValue<List<Category>>.data([])
        : ref.watch(categoriesProvider(_categoryTypeOf(_type)));

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.recurring
              ? (_isEditing ? '編輯固定收支' : '新增固定收支')
              : (_isEditing ? '編輯紀錄' : '新增紀錄'),
        ),
        actions: [
          if (_isEditing && !widget.recurring)
            IconButton(
              tooltip: '設成固定收支',
              icon: const Icon(Icons.repeat),
              onPressed: _saving ? null : _makeRecurring,
            ),
          if (widget.rule != null)
            IconButton(
              tooltip: widget.rule!.isPaused ? '恢復' : '暫停',
              icon: Icon(
                widget.rule!.isPaused
                    ? Icons.play_arrow_outlined
                    : Icons.pause_outlined,
              ),
              onPressed: _saving ? null : _togglePaused,
            ),
          if (_isEditing)
            IconButton(
              tooltip: '刪除',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : _confirmDelete,
            ),
        ],
      ),
      body: ReadableWidth(
        child: switch ((accountsAsync, categoriesAsync)) {
          (
            AsyncData(value: final accounts),
            AsyncData(value: final categories),
          ) =>
            _buildForm(context, accounts, categories),
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) => Center(child: Text('讀取失敗：$error')),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Widget _buildForm(
    BuildContext context,
    List<Account> allAccounts,
    List<Category> allCategories,
  ) {
    final initialEntry = widget.initial?.entry;
    final rule = widget.rule;
    _fillRecurringAmounts(allAccounts);

    // 封存的帳戶、隱藏的分類不給選；但如果正在編輯的紀錄（或固定收支）本來就用它，要保留。
    final keepAccounts = {
      initialEntry?.accountId,
      initialEntry?.toAccountId,
      rule?.accountId,
      rule?.toAccountId,
    };
    final accounts = [
      for (final a in allAccounts)
        if (!a.isArchived || keepAccounts.contains(a.id)) a,
    ];
    final keepCategories = {initialEntry?.categoryId, rule?.categoryId};
    final categories = [
      for (final c in allCategories)
        if (!c.isHidden || keepCategories.contains(c.id)) c,
    ];

    // 還沒選的欄位給預設值，記帳時不用每次都從頭選。
    final accountId = _accountId ??= accounts.firstOrNull?.id;
    // 選到的分類如果不在清單裡（還沒選，或剛在分類管理裡被隱藏、刪除），
    // 改選第一個，避免存成一筆用了隱藏分類的紀錄。
    if (!categories.any((c) => c.id == _categoryIds[_type])) {
      _categoryIds[_type] = categories.firstOrNull?.id;
    }
    final categoryId = _categoryIds[_type];

    // 子分類：隱藏的不給選（編輯中的紀錄本來就用的除外）。
    // 子分類還在載入時當作沒有，不擋住整個表單。
    final subsAsync = ref.watch(subcategoriesProvider);
    final allSubs = subsAsync.value?[categoryId] ?? const <Subcategory>[];
    final subcategories = [
      for (final s in allSubs)
        if (!s.isHidden ||
            s.id == initialEntry?.subcategoryId ||
            s.id == rule?.subcategoryId)
          s,
    ];
    // 選到的子分類不在清單裡（換了主分類、剛被隱藏或刪除），改成不指定。
    // 要等子分類載入完才判斷，否則編輯舊紀錄時，載入前的那一瞬間就會把它清掉。
    if (subsAsync.hasValue &&
        !subcategories.any((s) => s.id == _subcategoryIds[_type])) {
      _subcategoryIds[_type] = null;
    }
    final subcategoryId = _subcategoryIds[_type];

    if (_type == TransactionType.transfer) {
      _toAccountId ??= accounts.where((a) => a.id != accountId).firstOrNull?.id;
    }

    final isTransfer = _type == TransactionType.transfer;
    final theme = Theme.of(context);

    // 金額的幣別跟著（轉出）帳戶；兩個帳戶幣別不同時，要另外填轉入金額。
    final fromCurrency = _currencyOf(accounts, accountId);
    final toCurrency = _currencyOf(accounts, _toAccountId);
    final crossCurrency = isTransfer && fromCurrency.code != toCurrency.code;

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.recurring) ...[
            TextFormField(
              key: const Key('recurring-name'),
              controller: _nameController,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: '名稱',
                hintText: '例如：車貸、Netflix、薪水',
                border: OutlineInputBorder(),
              ),
              validator: (text) => (text ?? '').trim().isEmpty ? '請輸入名稱' : null,
            ),
            const SizedBox(height: 8),
          ],
          SegmentedButton<TransactionType>(
            segments: const [
              ButtonSegment(value: TransactionType.expense, label: Text('支出')),
              ButtonSegment(value: TransactionType.income, label: Text('收入')),
              ButtonSegment(value: TransactionType.transfer, label: Text('轉帳')),
            ],
            selected: {_type},
            onSelectionChanged: (selection) => setState(() {
              _type = selection.first;
              _showCategoryError = false;
            }),
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('amount'),
            controller: _amountController,
            autofocus: !_isEditing && !widget.recurring,
            keyboardType: TextInputType.numberWithOptions(
              decimal: fromCurrency.decimals > 0,
            ),
            // 台幣只能輸入整數，最多 9 位（999,999,999 元）；外幣可以有兩位小數。
            inputFormatters: _amountFormatters(fromCurrency),
            style: theme.textTheme.headlineMedium,
            decoration: InputDecoration(
              labelText: isTransfer && crossCurrency ? '轉出金額' : '金額',
              prefixText: '${fromCurrency.symbol} ',
              border: const OutlineInputBorder(),
            ),
            validator: (text) => _validateAmount(text, fromCurrency),
          ),
          const SizedBox(height: 16),
          if (!isTransfer) ...[
            Row(
              children: [
                Text('分類', style: theme.textTheme.titleSmall),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          CategoriesPage(initialType: _categoryTypeOf(_type)),
                    ),
                  ),
                  child: const Text('管理'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in categories)
                  ChoiceChip(
                    avatar: Icon(
                      iconForCategory(c.icon),
                      color: categoryColor(context, c.color),
                    ),
                    label: Text(c.name),
                    selected: c.id == categoryId,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      if (_categoryIds[_type] != c.id) {
                        _subcategoryIds[_type] = null;
                      }
                      _categoryIds[_type] = c.id;
                      _showCategoryError = false;
                    }),
                  ),
              ],
            ),
            if (categoryId != null) ...[
              const SizedBox(height: 16),
              Text('子分類（可不選）', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                key: const Key('subcategory-chips'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in subcategories)
                    ChoiceChip(
                      label: Text(s.name),
                      selected: s.id == subcategoryId,
                      // 再點一次已選的子分類，就取消選取。
                      onSelected: (selected) => setState(
                        () => _subcategoryIds[_type] = selected ? s.id : null,
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: const Text('新增'),
                    tooltip: '新增子分類',
                    onPressed: () => _addSubcategory(categoryId),
                  ),
                ],
              ),
            ],
            if (_showCategoryError)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '請選擇分類',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
          ],
          // key 帶上類型：切換支出／轉帳時重建欄位，標籤和預設值才會跟著更新。
          DropdownButtonFormField<int>(
            key: ValueKey('account-$isTransfer'),
            initialValue: accountId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: isTransfer ? '轉出帳戶' : '帳戶',
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    _accountLabel(a),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _accountId = id),
            validator: (id) => id == null ? '請選擇帳戶' : null,
          ),
          if (isTransfer) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              key: const ValueKey('to-account'),
              initialValue: _toAccountId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '轉入帳戶',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(
                      _accountLabel(a),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _toAccountId = id),
              validator: (id) {
                if (id == null) return '請選擇轉入帳戶';
                if (id == _accountId) return '轉出與轉入帳戶不能相同';
                return null;
              },
            ),
            if (crossCurrency) ...[
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('to-amount'),
                controller: _toAmountController,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: toCurrency.decimals > 0,
                ),
                inputFormatters: _amountFormatters(toCurrency),
                decoration: InputDecoration(
                  labelText: '轉入金額（${toCurrency.name}）',
                  helperText: '兩個帳戶的幣別不同，請填轉入帳戶實際收到的金額',
                  prefixText: '${toCurrency.symbol} ',
                  border: const OutlineInputBorder(),
                ),
                validator: (text) => _validateAmount(text, toCurrency),
              ),
            ],
          ],
          const SizedBox(height: 8),
          if (widget.recurring) ...[
            const SizedBox(height: 8),
            ScheduleFields(
              draft: _schedule,
              today: ref.watch(todayProvider),
              isNew: !_isEditing,
              onChanged: (draft) => setState(() => _schedule = draft),
            ),
            const SizedBox(height: 16),
          ] else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text(DateFormat('yyyy年M月d日 EEEE', 'zh_TW').format(_date)),
              onTap: _pickDate,
            ),
          TextFormField(
            controller: _noteController,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: '備註（選填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            child: const Text('儲存'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final categoryId = _categoryIds[_type];
    final needsCategory = _type != TransactionType.transfer;
    // 兩個檢查都要跑，讓所有錯誤一次顯示出來，不要一個一個冒出來。
    final formValid = _formKey.currentState!.validate();
    setState(() => _showCategoryError = needsCategory && categoryId == null);
    if (!formValid || _showCategoryError) return;
    // 名稱在表單最上面，捲到下面按儲存時，它可能已經不在畫面上，
    // 表單的檢查就不會跑到它，所以這裡再檢查一次。
    if (widget.recurring && _nameController.text.trim().isEmpty) {
      _showError('請輸入名稱');
      return;
    }

    setState(() => _saving = true);
    final dao = ref.read(databaseProvider).transactionsDao;
    final accounts = ref.read(allAccountsProvider).value ?? const <Account>[];
    final fromCurrency = _currencyOf(accounts, _accountId);
    final toCurrency = _currencyOf(accounts, _toAccountId);
    final amount = parseAmount(_amountController.text, fromCurrency.code)!;
    final toAmount =
        _type == TransactionType.transfer &&
            fromCurrency.code != toCurrency.code
        ? parseAmount(_toAmountController.text, toCurrency.code)
        : null;
    try {
      if (widget.recurring) {
        await _saveRecurring(
          amount: amount,
          toAmount: toAmount,
          categoryId: categoryId,
          subcategoryId: needsCategory ? _subcategoryIds[_type] : null,
        );
        if (!mounted) return;
        Navigator.of(context)
            .pop(_isEditing ? FormResult.updated : FormResult.created);
        return;
      }
      if (_isEditing) {
        await dao.replaceEntry(
          widget.initial!.entry.id,
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          toAmount: toAmount,
          categoryId: categoryId,
          subcategoryId: needsCategory ? _subcategoryIds[_type] : null,
          date: _date,
          note: _noteController.text,
        );
      } else {
        await dao.addEntry(
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          toAmount: toAmount,
          categoryId: categoryId,
          subcategoryId: needsCategory ? _subcategoryIds[_type] : null,
          date: _date,
          note: _noteController.text,
        );
      }
      // await 之後畫面可能已經關掉了，用 mounted 確認還在才能操作。
      if (!mounted) return;
      Navigator.of(context)
          .pop(_isEditing ? FormResult.updated : FormResult.created);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    } on StateError catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _saveRecurring({
    required int amount,
    required int? toAmount,
    required int? categoryId,
    required int? subcategoryId,
  }) async {
    final dao = ref.read(databaseProvider).recurringDao;
    final today = ref.read(todayProvider);
    final entry = RecurringEntry(
      name: _nameController.text,
      type: _type,
      amount: amount,
      accountId: _accountId!,
      toAccountId: _type == TransactionType.transfer ? _toAccountId : null,
      toAmount: toAmount,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      note: _noteController.text,
      confirmFirst: _schedule.confirmFirst,
    );
    final rule = widget.rule;
    if (rule == null) {
      await dao.createRule(
        entry,
        _schedule.toSchedule(),
        today: today,
        backfill: _schedule.backfill,
      );
    } else {
      await dao.updateRule(
        rule.id,
        entry,
        _schedule.toSchedule(),
        today: today,
      );
    }
  }

  /// 編輯紀錄時的「設成固定收支」：用表單上目前的內容，開啟新增固定收支的表單。
  Future<void> _makeRecurring() async {
    final accounts = ref.read(allAccountsProvider).value ?? const <Account>[];
    final from = _currencyOf(accounts, _accountId).code;
    final to = _currencyOf(accounts, _toAccountId).code;
    final isTransfer = _type == TransactionType.transfer;
    final categoryId = isTransfer ? null : _categoryIds[_type];
    final category = categoryId == null
        ? null
        : (ref.read(categoriesProvider(_categoryTypeOf(_type))).value ?? [])
              .where((c) => c.id == categoryId)
              .firstOrNull;
    final note = _noteController.text.trim();
    final seed = RecurringSeed(
      name: note.isNotEmpty ? note : (category?.name ?? '轉帳'),
      type: _type,
      amount: parseAmount(_amountController.text, from),
      accountId: _accountId,
      toAccountId: isTransfer ? _toAccountId : null,
      toAmount: isTransfer && from != to
          ? parseAmount(_toAmountController.text, to)
          : null,
      categoryId: categoryId,
      subcategoryId: isTransfer ? null : _subcategoryIds[_type],
      note: note,
      day: _date.day,
    );
    final result = await Navigator.of(context).push<FormResult>(
      MaterialPageRoute(
        builder: (_) => TransactionFormPage.recurring(seed: seed),
      ),
    );
    if (result == FormResult.created && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已新增固定收支')));
    }
  }

  Future<void> _togglePaused() async {
    final rule = widget.rule!;
    setState(() => _saving = true);
    await ref
        .read(databaseProvider)
        .recurringDao
        .setPaused(rule.id, !rule.isPaused, today: ref.read(todayProvider));
    if (!mounted) return;
    Navigator.of(context).pop(FormResult.updated);
  }

  Future<void> _confirmDelete() async {
    if (widget.recurring) return _confirmDeleteRecurring();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除這筆紀錄？'),
        content: const Text('刪除後無法復原。'),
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
    await ref
        .read(databaseProvider)
        .transactionsDao
        .deleteEntry(widget.initial!.entry.id);
    if (!mounted) return;
    Navigator.of(context).pop(FormResult.deleted);
  }

  Future<void> _confirmDeleteRecurring() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('刪除「${widget.rule!.name}」？'),
        content: const Text('之後不會再記入。已經記入的紀錄會保留。'),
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
    await ref.read(databaseProvider).recurringDao.deleteRule(widget.rule!.id);
    if (!mounted) return;
    Navigator.of(context).pop(FormResult.deleted);
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 記帳時順手新增子分類，新增後直接選取它。
  Future<void> _addSubcategory(int categoryId) async {
    final id = await showSubcategoryNameDialog<int>(
      context,
      title: '新增子分類',
      onSubmit: (name) => ref
          .read(databaseProvider)
          .subcategoriesDao
          .createSubcategory(categoryId: categoryId, name: name),
    );
    if (id != null && mounted) {
      setState(() => _subcategoryIds[_type] = id);
    }
  }

  static Currency _currencyOf(List<Account> accounts, int? id) => currencyOf(
    accounts.where((a) => a.id == id).firstOrNull?.currency ?? twd,
  );

  /// 外幣帳戶在選單上加註幣別，例如「日圓帳戶（JPY）」。
  static String _accountLabel(Account a) =>
      a.currency == twd ? a.name : '${a.name}（${a.currency}）';

  static List<TextInputFormatter> _amountFormatters(Currency currency) =>
      currency.decimals == 0
      ? [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(9),
        ]
      : [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?'))];

  static String? _validateAmount(String? text, Currency currency) {
    final amount = parseAmount(text ?? '', currency.code);
    if (amount == null) return '請輸入金額';
    if (amount <= 0) return '金額必須大於 0';
    return null;
  }

  static CategoryType _categoryTypeOf(TransactionType type) =>
      type == TransactionType.income
      ? CategoryType.income
      : CategoryType.expense;
}
