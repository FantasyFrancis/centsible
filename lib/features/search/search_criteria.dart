import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/local_date.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/tables.dart';
import '../../providers.dart';

/// 日期範圍的選項。
enum DatePreset {
  all('全部'),
  thisMonth('本月'),
  last3Months('近 3 個月'),
  thisYear('今年'),
  custom('自訂');

  const DatePreset(this.label);
  final String label;
}

/// 搜尋頁上的條件（階段 20）。和 [RecordSearch] 的差別：日期存的是「本月」
/// 這種選項，搜尋時才依今天換算成實際的日期，跨月之後「本月」也會跟著變。
class SearchCriteria {
  const SearchCriteria({
    this.keyword = '',
    this.datePreset = DatePreset.all,
    this.customFrom,
    this.customTo,
    this.types = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.subcategoryIds = const {},
    this.bareCategoryIds = const {},
    this.minAmount,
    this.maxAmount,
  });

  final String keyword;
  final DatePreset datePreset;
  final DateTime? customFrom;
  final DateTime? customTo;
  final Set<TransactionType> types;
  final Set<int> accountIds;

  /// 分類篩選（見 [RecordSearch]）：勾了整個主分類的放 [categoryIds]，
  /// 單獨勾的子分類放 [subcategoryIds]，單獨勾的「沒有子分類」放 [bareCategoryIds]。
  final Set<int> categoryIds;
  final Set<int> subcategoryIds;
  final Set<int> bareCategoryIds;
  final int? minAmount;
  final int? maxAmount;

  /// 有沒有設任何篩選（不含關鍵字）。
  bool get hasFilters =>
      datePreset != DatePreset.all ||
      types.isNotEmpty ||
      accountIds.isNotEmpty ||
      hasCategoryFilter ||
      minAmount != null ||
      maxAmount != null;

  bool get hasCategoryFilter =>
      categoryIds.isNotEmpty ||
      subcategoryIds.isNotEmpty ||
      bareCategoryIds.isNotEmpty;

  /// 什麼條件都沒有時不搜尋，畫面顯示說明（不然一打開就把全部紀錄列出來）。
  bool get isEmpty => keyword.trim().isEmpty && !hasFilters;

  /// 實際的日期範圍（兩端都包含）；「全部」是 null。
  ({DateTime from, DateTime to})? dateRange(DateTime today) =>
      switch (datePreset) {
        DatePreset.all => null,
        DatePreset.thisMonth => (
          from: DateTime(today.year, today.month),
          to: DateTime(today.year, today.month + 1, 0),
        ),
        // 本月和前兩個月，例如 12 月時是 10/1～12/31。
        DatePreset.last3Months => (
          from: DateTime(today.year, today.month - 2),
          to: DateTime(today.year, today.month + 1, 0),
        ),
        DatePreset.thisYear => (
          from: DateTime(today.year),
          to: DateTime(today.year, 12, 31),
        ),
        DatePreset.custom => (from: customFrom!, to: customTo!),
      };

  RecordSearch toQuery(DateTime today) {
    final range = dateRange(today);
    return RecordSearch(
      keyword: keyword,
      from: range == null ? null : toDateKey(range.from),
      to: range == null ? null : toDateKey(range.to),
      types: types,
      accountIds: accountIds,
      categoryIds: categoryIds,
      subcategoryIds: subcategoryIds,
      bareCategoryIds: bareCategoryIds,
      minAmount: minAmount,
      maxAmount: maxAmount,
    );
  }

  SearchCriteria copyWith({
    String? keyword,
    Set<TransactionType>? types,
    Set<int>? accountIds,
    Set<int>? categoryIds,
    Set<int>? subcategoryIds,
    Set<int>? bareCategoryIds,
  }) => SearchCriteria(
    keyword: keyword ?? this.keyword,
    datePreset: datePreset,
    customFrom: customFrom,
    customTo: customTo,
    types: types ?? this.types,
    accountIds: accountIds ?? this.accountIds,
    categoryIds: categoryIds ?? this.categoryIds,
    subcategoryIds: subcategoryIds ?? this.subcategoryIds,
    bareCategoryIds: bareCategoryIds ?? this.bareCategoryIds,
    minAmount: minAmount,
    maxAmount: maxAmount,
  );

  SearchCriteria withDate(DatePreset preset, {DateTime? from, DateTime? to}) =>
      SearchCriteria(
        keyword: keyword,
        datePreset: preset,
        customFrom: from,
        customTo: to,
        types: types,
        accountIds: accountIds,
        categoryIds: categoryIds,
        subcategoryIds: subcategoryIds,
        bareCategoryIds: bareCategoryIds,
        minAmount: minAmount,
        maxAmount: maxAmount,
      );

  SearchCriteria withAmount(int? min, int? max) => SearchCriteria(
    keyword: keyword,
    datePreset: datePreset,
    customFrom: customFrom,
    customTo: customTo,
    types: types,
    accountIds: accountIds,
    categoryIds: categoryIds,
    subcategoryIds: subcategoryIds,
    bareCategoryIds: bareCategoryIds,
    minAmount: min,
    maxAmount: max,
  );
}

class SearchCriteriaNotifier extends Notifier<SearchCriteria> {
  @override
  SearchCriteria build() => const SearchCriteria();

  void update(SearchCriteria Function(SearchCriteria) change) =>
      state = change(state);

  /// 清除所有篩選，關鍵字留著。
  void clearFilters() => state = SearchCriteria(keyword: state.keyword);
}

final searchCriteriaProvider =
    NotifierProvider<SearchCriteriaNotifier, SearchCriteria>(
      SearchCriteriaNotifier.new,
    );

/// 目前要載入幾筆結果。條件一改就回到第一批；捲到底再多載一批。
class SearchLimit extends Notifier<int> {
  @override
  int build() {
    ref.watch(searchCriteriaProvider);
    return TransactionsDao.searchPageSize;
  }

  void more() => state += TransactionsDao.searchPageSize;
}

final searchLimitProvider = NotifierProvider<SearchLimit, int>(SearchLimit.new);

/// 搜尋結果；沒有任何條件時是 null。紀錄有變動時自動更新。
final searchResultsProvider = StreamProvider<SearchResult?>((ref) {
  final criteria = ref.watch(searchCriteriaProvider);
  if (criteria.isEmpty) return Stream.value(null);
  final query = criteria.toQuery(ref.watch(todayProvider));
  return ref
      .watch(databaseProvider)
      .transactionsDao
      .watchSearch(query, limit: ref.watch(searchLimitProvider));
});

/// 明細頁的搜尋按鈕切到搜尋分頁時，要求搜尋框取得焦點（跳出鍵盤）。
/// 數字每加 1 就是一次要求。
class SearchFocusRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

final searchFocusRequestProvider = NotifierProvider<SearchFocusRequest, int>(
  SearchFocusRequest.new,
);
