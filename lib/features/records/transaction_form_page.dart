import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/amount_expression.dart';
import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../categories/categories_page.dart';
import '../categories/subcategory_name_dialog.dart';
import '../../data/daos/recurring_dao.dart';
import '../common/adaptive.dart';
import 'amount_keypad.dart';
import 'category_grid.dart';
import 'form_hints.dart';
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

  /// 金額欄、備註欄的焦點：金額欄有焦點時顯示計算機鍵盤，備註欄有焦點時顯示建議。
  final _amountFocus = FocusNode();
  final _noteFocus = FocusNode();

  /// 使用者自己選過帳戶（或從範本帶入）之後，就不再依分類自動換帳戶。
  bool _accountTouched = false;
  bool _toAccountTouched = false;

  /// 金額欄本身，用來在改了金額之後重新檢查（見 [_revalidateAmount]）。
  final _amountFieldKey = GlobalKey<FormFieldState<String>>();

  /// 計算機按「=」算不出來的原因，顯示在金額欄下面；再按其他鍵就清掉。
  String? _keypadError;

  /// 分類展開成全部（不只常用的）。
  bool _showAllCategories = false;

  /// 目前（轉出）帳戶的幣別，金額欄失去焦點時把算式換成結果要用。
  Currency _fromCurrency = currencyOf(twd);

  bool get _isEditing =>
      widget.recurring ? widget.rule != null : widget.initial != null;

  @override
  void initState() {
    super.initState();
    _amountFocus.addListener(_onAmountFocusChanged);
    _noteFocus.addListener(() => setState(() {}));
    // 打字時要重畫：金額旁邊的「= 結果」、備註的建議。
    _amountController.addListener(_rebuild);
    _amountController.addListener(_revalidateAmount);
    _noteController.addListener(_rebuild);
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
    _amountFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// 按儲存時金額有錯（例如「括號沒有配對」），紅字會一直留著，
  /// 因為表單只在按儲存時檢查。所以金額一改就重新檢查這一欄：
  /// 補好括號的那一下紅字就消失；還沒改好的話，紅字換成現在的原因。
  ///
  /// 等這一輪通知跑完再檢查：輸入框自己也在聽 controller，
  /// 它更新了欄位的值之後，檢查的才是新的金額。
  void _revalidateAmount() {
    Future.microtask(() {
      final field = _amountFieldKey.currentState;
      if (mounted && field != null && field.hasError) field.validate();
    });
  }

  /// 離開金額欄時，把算式（120+35）換成結果（155），看得清楚到底存多少。
  void _onAmountFocusChanged() {
    if (!_amountFocus.hasFocus) {
      final text = _amountController.text;
      if (hasAmountOperator(text)) {
        final value = evaluateAmount(text, _fromCurrency.code).value;
        if (value != null) {
          _amountController.text = plainAmount(value, _fromCurrency.code);
        }
      }
    }
    _rebuild();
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
      // body 要寫在 bottomNavigationBar 前面：_buildForm 會更新 _fromCurrency，
      // 計算機鍵盤要用它決定有沒有小數點。
      body: switch ((accountsAsync, categoriesAsync)) {
        (
          AsyncData(value: final accounts),
          AsyncData(value: final categories),
        ) =>
          ReadableWidth(child: _buildForm(context, accounts, categories)),
        (AsyncError(:final error), _) ||
        (_, AsyncError(:final error)) => Center(child: Text('讀取失敗：$error')),
        _ => const Center(child: CircularProgressIndicator()),
      },
      // 鍵盤和儲存按鈕放在 bottomNavigationBar：提示訊息（SnackBar）會出現在它上面，
      // 不會蓋住按鈕。打備註時跟著系統鍵盤往上移，按鈕一樣按得到。
      bottomNavigationBar: accountsAsync.hasValue && categoriesAsync.hasValue
          ? Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: _bottomBar(),
            )
          : null,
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
    final hints = ref.watch(formHintsProvider).value ?? FormHints.empty;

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

    // 常用的分類排前面（階段 19）。選到的分類如果不在清單裡（還沒選，
    // 或剛在分類管理裡被隱藏、刪除），改選最常用的那個，避免存成一筆用了隱藏分類的紀錄。
    final quick = hints.quickCategories(
      categories,
      selectedId: _categoryIds[_type],
    );
    if (!categories.any((c) => c.id == _categoryIds[_type])) {
      _categoryIds[_type] = (quick ?? categories).firstOrNull?.id;
    }
    final categoryId = _categoryIds[_type];
    final isTransfer = _type == TransactionType.transfer;

    // 還沒選的帳戶給預設值，記帳時不用每次都從頭選：
    // 新增紀錄時用「這個分類上次用的帳戶」，自己選過就不再自動換。
    final usable = {
      for (final a in accounts)
        if (!a.isArchived) a.id,
    };
    if (_suggestDefaults && !_accountTouched) {
      _accountId =
          hints.suggestedAccount(
            type: _type,
            categoryId: isTransfer ? null : categoryId,
            usable: usable,
          ) ??
          _accountId;
    }
    final accountId = _accountId ??= accounts.firstOrNull?.id;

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

    if (isTransfer) {
      if (_suggestDefaults && !_toAccountTouched) {
        final last = hints.lastTransferTo;
        if (last != null && usable.contains(last) && last != accountId) {
          _toAccountId = last;
        }
      }
      if (_toAccountId == accountId && !_toAccountTouched) _toAccountId = null;
      _toAccountId ??= accounts.where((a) => a.id != accountId).firstOrNull?.id;
    }

    final theme = Theme.of(context);

    // 金額的幣別跟著（轉出）帳戶；兩個帳戶幣別不同時，要另外填轉入金額。
    final fromCurrency = _currencyOf(accounts, accountId);
    _fromCurrency = fromCurrency;
    final toCurrency = _currencyOf(accounts, _toAccountId);
    final crossCurrency = isTransfer && fromCurrency.code != toCurrency.code;

    // 算式（120+35）旁邊顯示結果。
    final amountText = _amountController.text;
    String? preview;
    if (hasAmountOperator(amountText)) {
      final value = evaluateAmount(
        amountText,
        fromCurrency.code,
        lenient: true,
      ).value;
      if (value != null) {
        preview = '= ${formatAmount(value, fromCurrency.code)}';
      }
    }

    final noteSuggestions = _noteFocus.hasFocus
        ? hints.noteSuggestions(
            categoryId: isTransfer ? null : categoryId,
            typed: _noteController.text,
          )
        : const <String>[];

    // 不用 ListView：欄位不多，全部建好，表單檢查才會檢查到捲到畫面外的欄位。
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        key: const Key('form-scroll'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? '請輸入名稱' : null,
              ),
              const SizedBox(height: 8),
            ],
            if (_suggestDefaults) ...[
              _templateBar(allAccounts),
              const SizedBox(height: 8),
            ],
            SegmentedButton<TransactionType>(
              segments: const [
                ButtonSegment(
                  value: TransactionType.expense,
                  label: Text('支出'),
                ),
                ButtonSegment(value: TransactionType.income, label: Text('收入')),
                ButtonSegment(
                  value: TransactionType.transfer,
                  label: Text('轉帳'),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (selection) => setState(() {
                _type = selection.first;
                _showCategoryError = false;
              }),
            ),
            const SizedBox(height: 12),
            // 金額用 App 自己的計算機鍵盤（keyboardType 是 none，手機不跳出系統鍵盤）；
            // 實體鍵盤一樣可以打。
            KeyedSubtree(
              key: const Key('amount'),
              child: TextFormField(
                key: _amountFieldKey,
                controller: _amountController,
                focusNode: _amountFocus,
                autofocus: _suggestDefaults,
                keyboardType: TextInputType.none,
                showCursor: true,
                inputFormatters: [
                  AmountExpressionFormatter(decimals: fromCurrency.decimals),
                ],
                style: theme.textTheme.headlineMedium,
                decoration: InputDecoration(
                  labelText: isTransfer && crossCurrency ? '轉出金額' : '金額',
                  prefixText: '${fromCurrency.symbol} ',
                  suffixText: preview,
                  // 按「=」算不出來的原因（例如括號沒有配對）。
                  errorText: _keypadError,
                  suffixStyle: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (text) =>
                    evaluateAmount(text ?? '', fromCurrency.code).error,
                onChanged: (_) {
                  if (_keypadError != null) setState(() => _keypadError = null);
                },
              ),
            ),
            if (!widget.recurring) ...[const SizedBox(height: 8), _dateChips()],
            const SizedBox(height: 8),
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
              CategoryGrid(
                categories: categories,
                quick: quick,
                selectedId: categoryId,
                expanded: _showAllCategories,
                onToggleExpanded: () =>
                    setState(() => _showAllCategories = !_showAllCategories),
                onSelected: (id) => setState(() {
                  if (_categoryIds[_type] != id) {
                    _subcategoryIds[_type] = null;
                  }
                  _categoryIds[_type] = id;
                  _showCategoryError = false;
                }),
              ),
              if (categoryId != null) ...[
                const SizedBox(height: 12),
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
            // key 帶上類型和帳戶：切換支出／轉帳、或自動換了帳戶時重建欄位，
            // 標籤和選到的值才會跟著更新。
            DropdownButtonFormField<int>(
              key: ValueKey('account-$isTransfer-$accountId'),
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
              onChanged: (id) => setState(() {
                _accountId = id;
                _accountTouched = true;
              }),
              validator: (id) => id == null ? '請選擇帳戶' : null,
            ),
            if (isTransfer) ...[
              const SizedBox(height: 16),
              KeyedSubtree(
                key: const Key('to-account'),
                child: DropdownButtonFormField<int>(
                  key: ValueKey('to-account-$_toAccountId'),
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
                  onChanged: (id) => setState(() {
                    _toAccountId = id;
                    _toAccountTouched = true;
                  }),
                  validator: (id) {
                    if (id == null) return '請選擇轉入帳戶';
                    if (id == _accountId) return '轉出與轉入帳戶不能相同';
                    return null;
                  },
                ),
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
            const SizedBox(height: 16),
            if (widget.recurring) ...[
              ScheduleFields(
                draft: _schedule,
                today: ref.watch(todayProvider),
                isNew: !_isEditing,
                onChanged: (draft) => setState(() => _schedule = draft),
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              key: const Key('note'),
              controller: _noteController,
              focusNode: _noteFocus,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: '備註（選填）',
                border: OutlineInputBorder(),
              ),
            ),
            if (noteSuggestions.isNotEmpty)
              Wrap(
                key: const Key('note-suggestions'),
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '以前打過',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  for (final s in noteSuggestions)
                    ActionChip(
                      label: Text(s),
                      onPressed: () => setState(() {
                        _noteController.value = TextEditingValue(
                          text: s,
                          selection: TextSelection.collapsed(offset: s.length),
                        );
                      }),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// 新增一筆（不是編輯、不是固定收支）時，才自動選帳戶、顯示常用範本、
  /// 「儲存，再記一筆」。
  bool get _suggestDefaults => !_isEditing && !widget.recurring;

  /// 日期：今天、昨天、前天直接點；其他日期按日期打開月曆。
  Widget _dateChips() {
    final today = ref.watch(todayProvider);
    DateTime daysAgo(int n) => DateTime(today.year, today.month, today.day - n);
    // 今年的日期不寫年份，一排才放得下。
    final pattern = _date.year == today.year ? 'M月d日 EEEE' : 'yyyy年M月d日 EEEE';
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (n, label) in const [(0, '今天'), (1, '昨天'), (2, '前天')])
          ChoiceChip(
            key: Key('date-$n'),
            label: Text(label),
            showCheckmark: false,
            selected: _date == daysAgo(n),
            onSelected: (_) => setState(() => _date = daysAgo(n)),
          ),
        TextButton.icon(
          key: const Key('date-pick'),
          onPressed: _pickDate,
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(DateFormat(pattern, 'zh_TW').format(_date)),
        ),
      ],
    );
  }

  /// 常用範本：點一下用目前選的日期記好一筆並關閉；長按把範本帶進表單再改。
  /// （範本的 ActionChip 不加 tooltip：tooltip 會搶走長按。）
  Widget _templateBar(List<Account> allAccounts) {
    final templates = ref.watch(templatesProvider).value ?? const [];
    final archived = {
      for (final a in allAccounts)
        if (a.isArchived) a.id,
    };
    final usable = [
      for (final t in templates)
        if (!archived.contains(t.accountId) &&
            !archived.contains(t.toAccountId))
          t,
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final t in usable)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onLongPress: () => _fillFromTemplate(t, allAccounts),
                child: ActionChip(
                  key: Key('template-${t.id}'),
                  label: Text(
                    '${t.name} ${formatAmount(t.amount, _currencyOf(allAccounts, t.accountId).code)}',
                  ),
                  onPressed: _saving
                      ? null
                      : () => _recordTemplate(t, allAccounts),
                ),
              ),
            ),
          ActionChip(
            key: const Key('save-template'),
            avatar: const Icon(Icons.bookmark_add_outlined),
            label: Text(usable.isEmpty ? '把這筆存成常用範本' : '存成範本'),
            onPressed: _saving ? null : _saveAsTemplate,
          ),
        ],
      ),
    );
  }

  /// 「今天」「昨天」「前天」或「12月3日」，給提示訊息用。
  String _dateLabel(DateTime date) {
    final today = ref.read(todayProvider);
    final diff = DateTime(
      today.year,
      today.month,
      today.day,
    ).difference(date).inDays;
    return switch (diff) {
      0 => '今天',
      1 => '昨天',
      2 => '前天',
      _ => DateFormat('M月d日', 'zh_TW').format(date),
    };
  }

  Future<void> _recordTemplate(QuickTemplate t, List<Account> accounts) async {
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(databaseProvider);
    final transactions = db.transactionsDao;
    setState(() => _saving = true);
    final int id;
    try {
      id = await db.templatesDao.record(t, _date);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
      return;
    } on StateError catch (e) {
      _showError(e.message);
      return;
    }
    if (!mounted) return;
    final amount = formatAmount(
      t.amount,
      _currencyOf(accounts, t.accountId).code,
    );
    // 提示訊息放在上一頁（ScaffoldMessenger 是整個 App 共用的），表單關掉後還看得到。
    // 「復原」在表單關掉之後才會按到，所以先拿好 DAO，不用 ref。
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已記下：${t.name} $amount・${_dateLabel(_date)}'),
          action: SnackBarAction(
            label: '復原',
            onPressed: () => transactions.deleteEntry(id),
          ),
        ),
      );
    Navigator.of(context).pop();
  }

  void _fillFromTemplate(QuickTemplate t, List<Account> accounts) {
    setState(() {
      _type = t.type;
      _amountController.text = plainAmount(
        t.amount,
        _currencyOf(accounts, t.accountId).code,
      );
      _accountId = t.accountId;
      _accountTouched = true;
      _toAccountId = t.toAccountId;
      _toAccountTouched = t.toAccountId != null;
      if (t.toAmount != null) {
        _toAmountController.text = plainAmount(
          t.toAmount!,
          _currencyOf(accounts, t.toAccountId).code,
        );
      }
      if (t.categoryId != null) {
        _categoryIds[t.type] = t.categoryId;
        _subcategoryIds[t.type] = t.subcategoryId;
        _showAllCategories = true;
      }
      _noteController.text = t.note;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已帶入「${t.name}」，改好再儲存')));
  }

  /// 把表單上目前的內容存成常用範本。
  Future<void> _saveAsTemplate() async {
    final fields = _validFields();
    if (fields == null) return;
    final categories =
        ref.read(categoriesProvider(_categoryTypeOf(_type))).value ?? [];
    final subs = ref.read(subcategoriesProvider).value ?? const {};
    final note = _noteController.text.trim();
    final sub = (subs[fields.categoryId] ?? const <Subcategory>[])
        .where((s) => s.id == fields.subcategoryId)
        .firstOrNull;
    final category = categories
        .where((c) => c.id == fields.categoryId)
        .firstOrNull;
    final suggested = note.isNotEmpty
        ? note
        : (sub?.name ?? category?.name ?? '轉帳');
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _TemplateNameDialog(
        initial: suggested.length > 20 ? suggested.substring(0, 20) : suggested,
      ),
    );
    if (name == null || !mounted) return;
    try {
      await ref
          .read(databaseProvider)
          .templatesDao
          .createTemplate(
            name: name,
            type: _type,
            amount: fields.amount,
            accountId: _accountId!,
            toAccountId: _type == TransactionType.transfer
                ? _toAccountId
                : null,
            toAmount: fields.toAmount,
            categoryId: fields.categoryId,
            subcategoryId: fields.subcategoryId,
            note: _noteController.text,
          );
    } on ArgumentError catch (e) {
      _showError('${e.message}');
      return;
    } on StateError catch (e) {
      _showError(e.message);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('已存成常用範本「${name.trim()}」，下次點一下就記好')),
      );
  }

  /// 畫面最下面：計算機鍵盤（在填金額時）和儲存按鈕，不用捲動就按得到。
  Widget _bottomBar() {
    final keypad = _amountFocus.hasFocus;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        // heightFactor: 1：只和內容一樣高，不要撐滿整個畫面。
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: readableMaxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (keypad)
                  AmountKeypad(
                    controller: _amountController,
                    currencyCode: _fromCurrency.code,
                    onError: (error) {
                      if (error != _keypadError) {
                        setState(() => _keypadError = error);
                      }
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      if (keypad)
                        IconButton(
                          tooltip: '收起鍵盤',
                          icon: const Icon(Icons.keyboard_hide_outlined),
                          onPressed: _amountFocus.unfocus,
                        ),
                      if (_suggestDefaults) ...[
                        Expanded(
                          child: OutlinedButton(
                            key: const Key('save-next'),
                            onPressed: _saving ? null : () => _save(next: true),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                            ),
                            child: const FittedBox(child: Text('儲存，再記一筆')),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('儲存'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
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

  /// 檢查表單，通過的話回傳要存的金額和分類；沒通過回傳 null（錯誤已經顯示在畫面上）。
  ({int amount, int? toAmount, int? categoryId, int? subcategoryId})?
  _validFields() {
    final categoryId = _categoryIds[_type];
    final needsCategory = _type != TransactionType.transfer;
    // 兩個檢查都要跑，讓所有錯誤一次顯示出來，不要一個一個冒出來。
    final formValid = _formKey.currentState!.validate();
    setState(() => _showCategoryError = needsCategory && categoryId == null);
    if (!formValid || _showCategoryError) return null;
    final accounts = ref.read(allAccountsProvider).value ?? const <Account>[];
    final fromCurrency = _currencyOf(accounts, _accountId);
    final toCurrency = _currencyOf(accounts, _toAccountId);
    final amount = evaluateAmount(
      _amountController.text,
      fromCurrency.code,
    ).value!;
    final toAmount =
        _type == TransactionType.transfer &&
            fromCurrency.code != toCurrency.code
        ? parseAmount(_toAmountController.text, toCurrency.code)
        : null;
    return (
      amount: amount,
      toAmount: toAmount,
      categoryId: needsCategory ? categoryId : null,
      subcategoryId: needsCategory ? _subcategoryIds[_type] : null,
    );
  }

  /// 儲存。[next] 為 true 是「儲存，再記一筆」：存好之後不關閉，
  /// 清掉金額和備註，類型、分類、帳戶、日期留著，接著記下一筆。
  Future<void> _save({bool next = false}) async {
    final fields = _validFields();
    if (fields == null) return;
    // 名稱在表單最上面，捲到下面按儲存時，它可能已經不在畫面上，
    // 表單的檢查就不會跑到它，所以這裡再檢查一次。
    if (widget.recurring && _nameController.text.trim().isEmpty) {
      _showError('請輸入名稱');
      return;
    }

    setState(() => _saving = true);
    final dao = ref.read(databaseProvider).transactionsDao;
    final (:amount, :toAmount, :categoryId, :subcategoryId) = fields;
    try {
      if (widget.recurring) {
        await _saveRecurring(
          amount: amount,
          toAmount: toAmount,
          categoryId: categoryId,
          subcategoryId: subcategoryId,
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
          subcategoryId: subcategoryId,
          date: _date,
          note: _noteController.text,
        );
      } else {
        final id = await dao.addEntry(
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          toAmount: toAmount,
          categoryId: categoryId,
          subcategoryId: subcategoryId,
          date: _date,
          note: _noteController.text,
        );
        if (next) {
          if (!mounted) return;
          _startNext(id, amount);
          return;
        }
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

  /// 「儲存，再記一筆」存好之後：清掉金額和備註，游標回到金額。
  void _startNext(int savedId, int amount) {
    final dao = ref.read(databaseProvider).transactionsDao;
    final label = formatAmount(amount, _fromCurrency.code);
    setState(() {
      _saving = false;
      _amountController.clear();
      _toAmountController.clear();
      _noteController.clear();
    });
    _formKey.currentState?.reset();
    _amountFocus.requestFocus();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已記下 $label・${_dateLabel(_date)}，接著記下一筆'),
          action: SnackBarAction(
            label: '復原',
            onPressed: () => dao.deleteEntry(savedId),
          ),
        ),
      );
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

/// 存成常用範本時取名字。
class _TemplateNameDialog extends StatefulWidget {
  const _TemplateNameDialog({required this.initial});

  final String initial;

  @override
  State<_TemplateNameDialog> createState() => _TemplateNameDialogState();
}

class _TemplateNameDialogState extends State<_TemplateNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '請輸入範本名稱');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('存成常用範本'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('以後在新增紀錄畫面最上面點一下，就用今天（或選好的日期）記好這一筆。'),
          const SizedBox(height: 16),
          TextField(
            key: const Key('template-name'),
            controller: _controller,
            autofocus: true,
            maxLength: 20,
            decoration: InputDecoration(
              labelText: '範本名稱',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _submit, child: const Text('存起來')),
      ],
    );
  }
}
