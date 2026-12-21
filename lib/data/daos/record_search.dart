import '../../core/currency.dart';
import '../tables.dart';
import 'transactions_dao.dart';

/// 搜尋紀錄的條件（階段 20）。每一項都是「沒有填就不限制」，填了的條件全部都要符合。
class RecordSearch {
  const RecordSearch({
    this.keyword = '',
    this.from,
    this.to,
    this.types = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.subcategoryIds = const {},
    this.bareCategoryIds = const {},
    this.minAmount,
    this.maxAmount,
  });

  /// 只比對備註。用空白隔開的每個詞都要出現（順序不拘），英文不分大小寫。
  final String keyword;

  /// 日期範圍 `YYYY-MM-DD`，兩端都包含。
  final String? from;
  final String? to;

  /// 支出、收入、轉帳；空的代表不限。
  final Set<TransactionType> types;

  /// 帳戶：轉帳的轉出或轉入帳戶符合都算。
  final Set<int> accountIds;

  /// 主分類（包含它底下所有子分類）。轉帳沒有分類，選了分類就不會出現轉帳。
  final Set<int> categoryIds;

  /// 子分類（階段 20.1）。和 [categoryIds]、[bareCategoryIds] 是「或」的關係：
  /// 任何一個符合就算。三個都空的代表不限分類。
  final Set<int> subcategoryIds;

  /// 這些主分類底下「沒有子分類」的紀錄。
  final Set<int> bareCategoryIds;

  bool get hasCategoryFilter =>
      categoryIds.isNotEmpty ||
      subcategoryIds.isNotEmpty ||
      bareCategoryIds.isNotEmpty;

  /// 金額範圍，用台幣（元）比較，兩端都包含；外幣照帳戶目前的匯率換算，
  /// 和明細的每月合計同一套算法。
  final int? minAmount;
  final int? maxAmount;

  List<String> get words =>
      keyword.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
}

/// 搜尋結果：符合條件的筆數與合計（全部），加上目前載入的紀錄。
///
/// 符合的紀錄可能有好幾萬筆，一次全部讀出來要將近一秒，所以只先讀最新的一批，
/// 往下捲再讀下一批（見 [TransactionsDao.search]）。合計直接在資料庫算，不受影響。
class SearchResult {
  const SearchResult({
    required this.items,
    required this.count,
    required this.income,
    required this.expense,
  });

  /// 目前載入的紀錄，日期新的在前。一定是「一整天、一整天」地載入，
  /// 每天的小計才會正確。
  final List<TransactionDetails> items;

  /// 全部符合的筆數（含轉帳）。
  final int count;

  /// 全部符合的收入、支出合計（台幣）。轉帳不算。
  final int income;
  final int expense;

  bool get hasMore => items.length < count;
}

/// 把關鍵字裡的 `%`、`_` 跳脫，讓它們照字面比對，不當萬用字元。
String escapeLike(String text) =>
    text.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

/// 一筆金額換成台幣，和 [toTwd] 相同（SQLite 的 round 和 Dart 一樣是四捨五入、
/// 遠離零），金額範圍篩選用。
const twdAmountSql =
    "CASE WHEN accounts.currency = '$twd' THEN transactions.amount "
    'ELSE ROUND(transactions.amount / 100.0 * accounts.exchange_rate) END';
