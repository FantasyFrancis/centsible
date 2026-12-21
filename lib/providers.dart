import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/daos/accounts_dao.dart';
import 'data/daos/recurring_dao.dart';
import 'data/daos/transactions_dao.dart';
import 'features/records/form_hints.dart';
import 'data/database.dart';

/// 整個 App 共用同一個資料庫連線。
/// 測試時用 `databaseProvider.overrideWithValue(...)` 換成記憶體資料庫。
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// 「今天」。獨立成 provider，測試時可以固定成某一天，結果才不會隨執行日期改變。
final todayProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// 所有帳戶（包含已封存的）與目前餘額，資料變動時自動更新。帳戶頁使用。
final accountBalancesProvider = StreamProvider<List<AccountWithBalance>>((ref) {
  return ref
      .watch(databaseProvider)
      .accountsDao
      .watchBalances(includeArchived: true);
});

/// 某個帳戶的所有紀錄，從最舊排到最新（帳戶明細頁，階段 16）。
final accountEntriesProvider =
    StreamProvider.family<List<TransactionDetails>, int>((ref, accountId) {
      return ref
          .watch(databaseProvider)
          .transactionsDao
          .watchAccountDetails(accountId);
    });

/// 包含已封存的所有帳戶。編輯舊紀錄時，它的帳戶可能已經封存，仍然要能顯示。
final allAccountsProvider = StreamProvider<List<Account>>((ref) {
  return ref
      .watch(databaseProvider)
      .accountsDao
      .watchBalances(includeArchived: true)
      .map((list) => [for (final item in list) item.account]);
});

/// 某種類型的所有分類（包含隱藏的），由畫面自行決定要不要顯示隱藏的。
/// `.family`：同一種 provider，依參數（支出或收入）各自有一份。
final categoriesProvider = StreamProvider.family<List<Category>, CategoryType>((
  ref,
  type,
) {
  return ref
      .watch(databaseProvider)
      .categoriesDao
      .watchByType(type, includeHidden: true);
});

/// 明細頁目前顯示的月份（日固定為 1 號）。
class SelectedMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final today = ref.watch(todayProvider);
    return DateTime(today.year, today.month);
  }

  // DateTime 會自動進位、借位：1 月的前一個月是去年 12 月。
  void previous() => state = DateTime(state.year, state.month - 1);
  void next() => state = DateTime(state.year, state.month + 1);
  void reset() => ref.invalidateSelf();

  /// 直接跳到某個月（統計的趨勢圖、報表點某個月時用）。
  void select(DateTime month) => state = DateTime(month.year, month.month);
}

final selectedMonthProvider = NotifierProvider<SelectedMonth, DateTime>(
  SelectedMonth.new,
);

/// 目前選取月份的所有紀錄（附帳戶與分類）。換月份時自動改查新的月份。
final monthEntriesProvider = StreamProvider<List<TransactionDetails>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(databaseProvider)
      .transactionsDao
      .watchMonthDetails(month.year, month.month);
});

/// 所有紀錄（附帳戶與分類），從最舊排到最新。統計的趨勢和報表用。
final allEntriesProvider = StreamProvider<List<TransactionDetails>>((ref) {
  return ref.watch(databaseProvider).transactionsDao.watchAllDetails();
});

/// 主畫面的分頁，順序就是導覽列上的順序。
/// 搜尋（階段 20）放在「更多」前面，原本四個分頁的位置不變。
enum HomeTab { records, stats, accounts, search, more }

/// 目前在哪個分頁。放在 provider 裡，明細頁的搜尋按鈕才能切到搜尋分頁。
class CurrentHomeTab extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.records;

  void select(HomeTab tab) => state = tab;
}

final homeTabProvider = NotifierProvider<CurrentHomeTab, HomeTab>(
  CurrentHomeTab.new,
);

/// 明細頁的兩種顯示方式。
enum RecordsView { list, calendar }

/// 明細頁目前用列表還是月曆顯示。
class RecordsViewMode extends Notifier<RecordsView> {
  @override
  RecordsView build() => RecordsView.list;

  void toggle() => state = state == RecordsView.list
      ? RecordsView.calendar
      : RecordsView.list;
}

final recordsViewProvider = NotifierProvider<RecordsViewMode, RecordsView>(
  RecordsViewMode.new,
);

/// 月曆上選到的那一天。
///
/// build 裡 watch 了 selectedMonthProvider：換月份時這個 provider 會重新 build，
/// 選到的日子自動重設，不會出現「看 11 月，卻選著 12 月 5 日」的情況。
/// 預設值見 [defaultDayOf]。
class SelectedDay extends Notifier<DateTime> {
  @override
  DateTime build() =>
      defaultDayOf(ref.watch(selectedMonthProvider), ref.watch(todayProvider));

  void select(DateTime day) => state = DateTime(day.year, day.month, day.day);
}

final selectedDayProvider = NotifierProvider<SelectedDay, DateTime>(
  SelectedDay.new,
);

/// 看 [month] 這個月時，預設的日子：本月是今天，其他月份是那個月的 1 號
/// （補記帳通常從月初開始）。月曆的預設選取和新增紀錄的預設日期都用它。
DateTime defaultDayOf(DateTime month, DateTime today) {
  final isCurrentMonth = month.year == today.year && month.month == today.month;
  return isCurrentMonth
      ? DateTime(today.year, today.month, today.day)
      : DateTime(month.year, month.month, 1);
}

/// 所有子分類（包含隱藏的），依主分類分組：`{主分類 id: [子分類…]}`。
final subcategoriesProvider = StreamProvider<Map<int, List<Subcategory>>>((
  ref,
) {
  return ref.watch(databaseProvider).subcategoriesDao.watchAllGrouped();
});

/// 帳戶的別名（帳號末碼、匯入時記住的對應），階段 16。
final accountAliasesProvider = StreamProvider<List<AccountAlias>>((ref) {
  return ref.watch(databaseProvider).accountAliasesDao.watchAll();
});

/// 所有帳戶群組，依順序排列。
final accountGroupsProvider = StreamProvider<List<AccountGroup>>((ref) {
  return ref.watch(databaseProvider).accountGroupsDao.watchAll();
});

/// 所有固定收支（使用中的依下次日期，暫停、已結束的在後面）。
final recurringRulesProvider = StreamProvider<List<RecurringRule>>((ref) {
  return ref.watch(databaseProvider).recurringDao.watchAll();
});

/// 到今天為止到期、等使用者確認金額的固定收支。
final pendingRecurringProvider = Provider<List<PendingOccurrence>>((ref) {
  final rules = ref.watch(recurringRulesProvider).value ?? const [];
  return pendingOccurrences(rules, ref.watch(todayProvider));
});

/// 預算（每月總預算是 categoryId 為 null 的那一筆）。
final budgetsProvider = StreamProvider<List<Budget>>((ref) {
  return ref.watch(databaseProvider).budgetsDao.watchAll();
});

/// 新增紀錄畫面的提示：常用分類、各分類上次用的帳戶、以前打過的備註（階段 19）。
final formHintsProvider = StreamProvider<FormHints>((ref) {
  return ref
      .watch(databaseProvider)
      .transactionsDao
      .watchRecent()
      .map(FormHints.fromRecent);
});

/// 常用範本，依排列順序（階段 19）。
final templatesProvider = StreamProvider<List<QuickTemplate>>((ref) {
  return ref.watch(databaseProvider).templatesDao.watchAll();
});
