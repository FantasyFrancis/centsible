import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../core/money.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import '../records/records_summary.dart';
import '../records/records_widgets.dart';
import 'search_criteria.dart';

/// 搜尋分頁（階段 20）：用備註裡的字找紀錄，再用日期、類型、帳戶、分類、金額篩選。
/// 結果和明細頁一樣依日期分組，最上面是筆數和收入、支出合計。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounce;
  int _handledFocusRequest = 0;

  @override
  void initState() {
    super.initState();
    _controller.text = ref.read(searchCriteriaProvider).keyword;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// 打字時等停下來 0.3 秒才搜尋，不要每打一個字就查一次。
  void _onChanged(String text) {
    setState(() {}); // 更新清除按鈕
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _setKeyword(text),
    );
  }

  void _setKeyword(String text) {
    _debounce?.cancel();
    ref
        .read(searchCriteriaProvider.notifier)
        .update((c) => c.copyWith(keyword: text));
  }

  void _clear() {
    _controller.clear();
    _setKeyword('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 明細頁的搜尋按鈕要求跳出鍵盤。用 watch 比對次數，而不是 listen：
    // 切換分頁的當下這一頁還在背景（監聽暫停），重建時才看得到新的要求。
    final focusRequest = ref.watch(searchFocusRequestProvider);
    if (focusRequest != _handledFocusRequest) {
      _handledFocusRequest = focusRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: TextField(
          key: const Key('search-field'),
          controller: _controller,
          focusNode: _focusNode,
          onChanged: _onChanged,
          onSubmitted: _setKeyword,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '搜尋備註',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    key: const Key('search-clear'),
                    tooltip: '清除',
                    icon: const Icon(Icons.close),
                    onPressed: _clear,
                  ),
            filled: true,
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
      body: ReadableWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _FilterBar(),
            const Divider(height: 1),
            const Expanded(child: _Results()),
          ],
        ),
      ),
    );
  }
}

/// 篩選條件：每一項是一顆按鈕，有設定時亮起來並顯示設定的內容。
class _FilterBar extends ConsumerWidget {
  const _FilterBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final criteria = ref.watch(searchCriteriaProvider);
    final today = ref.watch(todayProvider);
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final expense =
        ref.watch(categoriesProvider(CategoryType.expense)).value ?? const [];
    final income =
        ref.watch(categoriesProvider(CategoryType.income)).value ?? const [];
    final subcategories =
        ref.watch(subcategoriesProvider).value ??
        const <int, List<Subcategory>>{};
    final notifier = ref.read(searchCriteriaProvider.notifier);

    String names<T>(Iterable<T> items, String Function(T) name, String empty) {
      final list = items.map(name).toList();
      if (list.isEmpty) return empty;
      if (list.length == 1) return list.single;
      return '$empty ${list.length} 個';
    }

    final dateLabel = switch (criteria.datePreset) {
      DatePreset.all => '日期',
      DatePreset.custom => _rangeText(criteria.dateRange(today)!, today),
      final preset => preset.label,
    };
    final typeLabel = criteria.types.isEmpty
        ? '類型'
        : [
            for (final t in TransactionType.values)
              if (criteria.types.contains(t)) _typeName(t),
          ].join('、');
    final accountLabel = names(
      accounts.where((a) => criteria.accountIds.contains(a.id)),
      (a) => a.name,
      '帳戶',
    );
    final categoryLabel = names(
      [
        for (final c in [...expense, ...income])
          if (criteria.categoryIds.contains(c.id))
            c.name
          else ...[
            for (final s in subcategories[c.id] ?? const <Subcategory>[])
              if (criteria.subcategoryIds.contains(s.id)) '${c.name}・${s.name}',
            if (criteria.bareCategoryIds.contains(c.id)) '${c.name}・沒有子分類',
          ],
      ],
      (name) => name,
      '分類',
    );
    final amountLabel = _amountText(criteria.minAmount, criteria.maxAmount);

    Widget chip(String key, String label, bool selected, VoidCallback onTap) =>
        FilterChip(
          key: Key('filter-$key'),
          // 右邊的向下箭頭提醒「點了可以選」。
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      // Wrap：字體放大、螢幕很窄時自動換行，每一個條件都看得到。
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          chip(
            'date',
            dateLabel,
            criteria.datePreset != DatePreset.all,
            () => _pickDate(context, ref, criteria, today),
          ),
          chip(
            'type',
            typeLabel,
            criteria.types.isNotEmpty,
            () => _pickTypes(context, notifier, criteria),
          ),
          chip(
            'account',
            accountLabel,
            criteria.accountIds.isNotEmpty,
            () => _pickAccounts(context, notifier, criteria, accounts),
          ),
          chip(
            'category',
            categoryLabel,
            criteria.hasCategoryFilter,
            () => _pickCategories(
              context,
              notifier,
              criteria,
              expense,
              income,
              subcategories,
            ),
          ),
          chip(
            'amount',
            amountLabel ?? '金額',
            amountLabel != null,
            () => _pickAmount(context, notifier, criteria),
          ),
          if (criteria.hasFilters)
            ActionChip(
              key: const Key('filter-clear'),
              avatar: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('清除篩選'),
              onPressed: notifier.clearFilters,
            ),
        ],
      ),
    );
  }
}

String _typeName(TransactionType type) => switch (type) {
  TransactionType.expense => '支出',
  TransactionType.income => '收入',
  TransactionType.transfer => '轉帳',
};

/// 「2026/1/1～3/31」：同一年的結束日期不寫年份；今年的開始日期也不寫。
String _rangeText(({DateTime from, DateTime to}) range, DateTime today) {
  final from = range.from.year == today.year && range.to.year == today.year
      ? DateFormat('M/d').format(range.from)
      : DateFormat('y/M/d').format(range.from);
  final to = range.to.year == range.from.year
      ? DateFormat('M/d').format(range.to)
      : DateFormat('y/M/d').format(range.to);
  return '$from～$to';
}

String? _amountText(int? min, int? max) {
  if (min == null && max == null) return null;
  if (max == null) return '\$${formatMoney(min!)} 以上';
  if (min == null) return '\$${formatMoney(max)} 以下';
  return '\$${formatMoney(min)}～${formatMoney(max)}';
}

Future<void> _pickDate(
  BuildContext context,
  WidgetRef ref,
  SearchCriteria criteria,
  DateTime today,
) async {
  final preset = await showModalBottomSheet<DatePreset>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: RadioGroup<DatePreset>(
        groupValue: criteria.datePreset,
        onChanged: (value) => Navigator.of(context).pop(value),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in DatePreset.values)
              RadioListTile<DatePreset>(
                key: Key('date-${p.name}'),
                value: p,
                title: Text(p.label),
                subtitle: switch (p) {
                  DatePreset.all => null,
                  // 自訂：已經選過的話顯示選了哪段。
                  DatePreset.custom =>
                    criteria.datePreset == DatePreset.custom
                        ? Text(_rangeText(criteria.dateRange(today)!, today))
                        : null,
                  _ => Text(
                    _rangeText(criteria.withDate(p).dateRange(today)!, today),
                  ),
                },
              ),
          ],
        ),
      ),
    ),
  );
  if (preset == null || !context.mounted) return;
  final notifier = ref.read(searchCriteriaProvider.notifier);
  if (preset != DatePreset.custom) {
    notifier.update((c) => c.withDate(preset));
    return;
  }
  final first = DateTime(2000);
  final last = DateTime(today.year + 1, 12, 31);
  final current = criteria.dateRange(today);
  final picked = await showDateRangePicker(
    context: context,
    firstDate: first,
    lastDate: last,
    currentDate: today,
    initialDateRange: current == null
        ? null
        : DateTimeRange(start: current.from, end: current.to),
    helpText: '選擇日期範圍',
    saveText: '確定',
  );
  if (picked == null) return;
  notifier.update(
    (c) => c.withDate(DatePreset.custom, from: picked.start, to: picked.end),
  );
}

/// 複選清單的底部面板：勾好按「完成」才套用。
Future<Set<T>?> _pickMany<T>(
  BuildContext context, {
  required String title,
  required Set<T> selected,
  required List<Widget Function(Set<T> chosen, void Function(T) toggle)> rows,
}) {
  final chosen = {...selected};
  return showModalBottomSheet<Set<T>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void toggle(T value) => setState(
          () =>
              chosen.contains(value) ? chosen.remove(value) : chosen.add(value),
        );
        return _SheetLayout(
          title: title,
          onNone: () => setState(chosen.clear),
          onDone: () => Navigator.of(context).pop(chosen),
          children: [for (final row in rows) row(chosen, toggle)],
        );
      },
    ),
  );
}

Future<void> _pickTypes(
  BuildContext context,
  SearchCriteriaNotifier notifier,
  SearchCriteria criteria,
) async {
  final result = await _pickMany<TransactionType>(
    context,
    title: '類型',
    selected: criteria.types,
    rows: [
      for (final type in TransactionType.values)
        (chosen, toggle) => CheckboxListTile(
          key: Key('pick-type-${type.name}'),
          value: chosen.contains(type),
          onChanged: (_) => toggle(type),
          title: Text(_typeName(type)),
        ),
    ],
  );
  if (result != null) notifier.update((c) => c.copyWith(types: result));
}

Future<void> _pickAccounts(
  BuildContext context,
  SearchCriteriaNotifier notifier,
  SearchCriteria criteria,
  List<Account> accounts,
) async {
  final result = await _pickMany<int>(
    context,
    title: '帳戶（轉帳的轉出、轉入都算）',
    selected: criteria.accountIds,
    rows: [
      for (final account in accounts)
        (chosen, toggle) => CheckboxListTile(
          key: Key('pick-account-${account.id}'),
          value: chosen.contains(account.id),
          onChanged: (_) => toggle(account.id),
          title: Text(account.name),
          subtitle: account.isArchived ? const Text('已封存') : null,
        ),
    ],
  );
  if (result != null) notifier.update((c) => c.copyWith(accountIds: result));
}

/// 分類的選擇結果：整個主分類、單獨的子分類、單獨的「沒有子分類」。
typedef _CategoryPick = ({Set<int> whole, Set<int> subs, Set<int> bare});

Future<void> _pickCategories(
  BuildContext context,
  SearchCriteriaNotifier notifier,
  SearchCriteria criteria,
  List<Category> expense,
  List<Category> income,
  Map<int, List<Subcategory>> subcategories,
) async {
  final result = await showModalBottomSheet<_CategoryPick>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _CategorySheet(
      expense: expense,
      income: income,
      subcategories: subcategories,
      initial: (
        whole: criteria.categoryIds,
        subs: criteria.subcategoryIds,
        bare: criteria.bareCategoryIds,
      ),
    ),
  );
  if (result == null) return;
  notifier.update(
    (c) => c.copyWith(
      categoryIds: result.whole,
      subcategoryIds: result.subs,
      bareCategoryIds: result.bare,
    ),
  );
}

/// 分類的底部面板（階段 20.1）：勾主分類就包含底下全部子分類；
/// 點右邊的箭頭展開，可以單獨勾子分類或「沒有子分類」。
///
/// 主分類的勾勾有三種樣子：全勾（整個主分類）、一槓（只勾了部分子分類）、空的。
/// 全勾時取消其中一個子分類，就變成「其餘的子分類」；子分類一個一個勾到全部都勾了，
/// 也會自動變回全勾，兩種勾法的結果一樣。
class _CategorySheet extends StatefulWidget {
  const _CategorySheet({
    required this.expense,
    required this.income,
    required this.subcategories,
    required this.initial,
  });

  final List<Category> expense;
  final List<Category> income;
  final Map<int, List<Subcategory>> subcategories;
  final _CategoryPick initial;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  late final Set<int> _whole = {...widget.initial.whole};
  late final Set<int> _subs = {...widget.initial.subs};
  late final Set<int> _bare = {...widget.initial.bare};

  /// 展開的主分類：一開始展開「只勾了一部分」的，看得出勾了哪些。
  late final Set<int> _expanded = {
    for (final c in [...widget.expense, ...widget.income])
      if (_stateOf(c.id) == null) c.id,
  };

  List<Subcategory> _subsOf(int categoryId) =>
      widget.subcategories[categoryId] ?? const [];

  /// true：整個主分類；null：只勾了部分；false：沒勾。
  bool? _stateOf(int categoryId) {
    if (_whole.contains(categoryId)) return true;
    if (_bare.contains(categoryId) ||
        _subsOf(categoryId).any((s) => _subs.contains(s.id))) {
      return null;
    }
    return false;
  }

  void _toggleCategory(int categoryId) => setState(() {
    if (_whole.remove(categoryId)) return;
    _whole.add(categoryId);
    _subs.removeAll(_subsOf(categoryId).map((s) => s.id));
    _bare.remove(categoryId);
  });

  /// 勾或取消一個子分類（[subId] 是 null 代表「沒有子分類」）。
  void _toggleChild(int categoryId, int? subId) => setState(() {
    final subIds = _subsOf(categoryId).map((s) => s.id);
    if (_whole.remove(categoryId)) {
      // 原本是整個主分類：先展開成「每個子分類都勾」，再取消這一個。
      _subs.addAll(subIds);
      _bare.add(categoryId);
    }
    if (subId == null) {
      if (!_bare.remove(categoryId)) _bare.add(categoryId);
    } else {
      if (!_subs.remove(subId)) _subs.add(subId);
    }
    if (_bare.contains(categoryId) && subIds.every(_subs.contains)) {
      _whole.add(categoryId);
      _subs.removeAll(subIds);
      _bare.remove(categoryId);
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    Widget child({
      required Key key,
      required bool value,
      required VoidCallback onTap,
      required String title,
      String? subtitle,
    }) => CheckboxListTile(
      key: key,
      value: value,
      onChanged: (_) => onTap(),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 24),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
    );

    List<Widget> rows(Category category) {
      final subs = _subsOf(category.id);
      final expanded = _expanded.contains(category.id);
      final whole = _whole.contains(category.id);
      return [
        CheckboxListTile(
          key: Key('pick-category-${category.id}'),
          tristate: true,
          value: _stateOf(category.id),
          onChanged: (_) => _toggleCategory(category.id),
          controlAffinity: ListTileControlAffinity.leading,
          title: Row(
            children: [
              Icon(
                iconForCategory(category.icon),
                color: Color(category.color),
              ),
              const SizedBox(width: 12),
              Flexible(child: Text(category.name)),
            ],
          ),
          subtitle: category.isHidden ? const Text('已隱藏') : null,
          // 沒有子分類的主分類不用展開。
          secondary: subs.isEmpty
              ? null
              : IconButton(
                  key: Key('expand-category-${category.id}'),
                  tooltip: expanded ? '收起子分類' : '展開子分類',
                  icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                  onPressed: () => setState(
                    () => expanded
                        ? _expanded.remove(category.id)
                        : _expanded.add(category.id),
                  ),
                ),
        ),
        if (expanded && subs.isNotEmpty) ...[
          for (final sub in subs)
            child(
              key: Key('pick-subcategory-${sub.id}'),
              value: whole || _subs.contains(sub.id),
              onTap: () => _toggleChild(category.id, sub.id),
              title: sub.name,
              subtitle: sub.isHidden ? '已隱藏' : null,
            ),
          child(
            key: Key('pick-bare-${category.id}'),
            value: whole || _bare.contains(category.id),
            onTap: () => _toggleChild(category.id, null),
            title: '沒有子分類',
          ),
        ],
      ];
    }

    return _SheetLayout(
      title: '分類（勾主分類就包含子分類）',
      onNone: () => setState(() {
        _whole.clear();
        _subs.clear();
        _bare.clear();
      }),
      onDone: () =>
          Navigator.of(context)
              .pop<_CategoryPick>((whole: _whole, subs: _subs, bare: _bare)),
      children: [
        header('支出'),
        for (final c in widget.expense) ...rows(c),
        header('收入'),
        for (final c in widget.income) ...rows(c),
      ],
    );
  }
}

/// 複選底部面板的外框：標題、「不限」、「完成」，下面是可以捲的清單。
class _SheetLayout extends StatelessWidget {
  const _SheetLayout({
    required this.title,
    required this.onNone,
    required this.onDone,
    required this.children,
  });

  final String title;
  final VoidCallback onNone;
  final VoidCallback onDone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    key: const Key('pick-none'),
                    onPressed: onNone,
                    child: const Text('不限'),
                  ),
                  FilledButton(
                    key: const Key('pick-done'),
                    onPressed: onDone,
                    child: const Text('完成'),
                  ),
                ],
              ),
            ),
            Flexible(child: ListView(shrinkWrap: true, children: children)),
          ],
        ),
      ),
    );
  }
}

Future<void> _pickAmount(
  BuildContext context,
  SearchCriteriaNotifier notifier,
  SearchCriteria criteria,
) async {
  final result = await showDialog<({int? min, int? max})>(
    context: context,
    builder: (context) =>
        _AmountDialog(min: criteria.minAmount, max: criteria.maxAmount),
  );
  if (result != null) {
    notifier.update((c) => c.withAmount(result.min, result.max));
  }
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({this.min, this.max});

  final int? min;
  final int? max;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _min = TextEditingController(text: widget.min?.toString() ?? '');
  late final _max = TextEditingController(text: widget.max?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _submit() {
    final min = int.tryParse(_min.text);
    final max = int.tryParse(_max.text);
    if (min != null && max != null && min > max) {
      setState(() => _error = '最少不能比最多大');
      return;
    }
    Navigator.of(context).pop((min: min, max: max));
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration decoration(String label) => InputDecoration(
      labelText: label,
      prefixText: '\$ ',
      hintText: '不限',
      border: const OutlineInputBorder(),
    );
    return AlertDialog(
      title: const Text('金額'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('amount-min'),
            controller: _min,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: decoration('最少'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('amount-max'),
            controller: _max,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: decoration('最多'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? '兩端都包含。外幣照帳戶的匯率換成台幣比較。',
            style: TextStyle(
              color: _error == null
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('amount-clear'),
          onPressed: () => Navigator.of(context).pop((min: null, max: null)),
          child: const Text('不限'),
        ),
        FilledButton(
          key: const Key('amount-ok'),
          onPressed: _submit,
          child: const Text('確定'),
        ),
      ],
    );
  }
}

class _Results extends ConsumerStatefulWidget {
  const _Results();

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  /// 已經為「載入了幾筆」要求過下一批，避免同一批重複要求。
  int? _requestedAfter;

  void _loadMore(SearchResult result) {
    if (!result.hasMore || _requestedAfter == result.items.length) return;
    _requestedAfter = result.items.length;
    // 不能在 build 的途中改 provider，等這一格畫完再要求。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(searchLimitProvider.notifier).more();
    });
  }

  @override
  Widget build(BuildContext context) {
    final criteria = ref.watch(searchCriteriaProvider);
    final async = ref.watch(searchResultsProvider);
    final today = ref.watch(todayProvider);
    // 換條件時先留著上一次的結果，新的出來再換，畫面不會一直閃。
    final result = async.value;

    if (criteria.isEmpty) {
      return const _Message(
        key: Key('search-hint'),
        icon: Icons.manage_search,
        lines: ['輸入備註裡的字找紀錄', '或用上面的條件篩選：日期、類型、帳戶、分類、金額'],
      );
    }
    if (result == null) {
      return async.hasError
          ? Center(child: Text('搜尋失敗：${async.error}'))
          : const Center(child: CircularProgressIndicator());
    }
    if (result.count == 0) {
      return const _Message(
        key: Key('search-empty'),
        icon: Icons.search_off,
        lines: ['找不到符合的紀錄', '換個字，或放寬篩選條件'],
      );
    }

    final groups = groupByDay(result.items);
    final theme = Theme.of(context);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              '找到 ${formatMoney(result.count)} 筆',
              key: const Key('search-count'),
              style: theme.textTheme.titleSmall,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: MonthSummaryCard(
            totals: Totals(income: result.income, expense: result.expense),
          ),
        ),
        SliverList.builder(
          itemCount: groups.length,
          itemBuilder: (context, i) {
            // 快捲到底時先載下一批。
            if (i >= groups.length - 5) _loadMore(result);
            return DaySection(group: groups[i], currentYear: today.year);
          },
        ),
        SliverToBoxAdapter(
          child: result.hasMore
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox(height: 24),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({super.key, required this.icon, required this.lines});

  final IconData icon;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: color),
            const SizedBox(height: 12),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  line,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: color),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
