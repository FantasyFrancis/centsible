import '../../core/local_date.dart';
import '../database.dart';

/// 截圖匯入（階段 13）：產生要貼給 AI 聊天 App 的指令。
///
/// 純函式，不碰資料庫：分類、帳戶由呼叫的人查好傳進來，方便測試。
///
/// 指令的重點：
/// - 輸出格式和上帳了 CSV 相同，匯入時直接沿用階段 9 的匯入流程
/// - 附上現有的分類、子分類名稱，要求只能用這些，匯入時就不會冒出一堆新分類
/// - 帳戶由使用者先選好（一批截圖通常都是同一個帳戶的）
/// - 退款記成收入（意外收入）；認不出分類時用「其他雜項」，店名寫在備註
/// - 轉帳（階段 16）：帳戶附上帳號末碼，AI 才認得出截圖上的帳號是哪個帳戶；
///   轉進來的也寫成轉帳；對不上的照抄帳號，匯入預覽時再由使用者對應
///   （data/import/account_matching.dart）
class AiPromptInput {
  const AiPromptInput({
    required this.account,
    required this.otherAccounts,
    this.accountIdentifiers = const {},
    required this.expenseCategories,
    required this.incomeCategories,
    required this.subcategories,
    required this.today,
  });

  /// 這批截圖是哪個帳戶的。
  final String account;

  /// 使用者的其他帳戶名稱（轉帳用）。
  final List<String> otherAccounts;

  /// 帳戶的帳號末碼或識別文字（帳戶表單填的）：`{帳戶名稱: [別名…]}`。
  final Map<String, List<String>> accountIdentifiers;

  /// 沒有隱藏的分類，依排列順序。
  final List<Category> expenseCategories;
  final List<Category> incomeCategories;

  /// 沒有隱藏的子分類：`{主分類 id: [子分類…]}`。
  final Map<int, List<Subcategory>> subcategories;

  final DateTime today;
}

/// 認不出分類時用的支出分類：有「其他雜項」用它，否則用排在最後的支出分類。
String fallbackExpenseCategory(List<Category> expense) =>
    _preferred(expense, ['其他雜項', '其他']) ?? '其他雜項';

/// 退款用的收入分類：有「意外收入」用它，否則用排在最後的收入分類。
String refundIncomeCategory(List<Category> income) =>
    _preferred(income, ['意外收入', '其他']) ?? '意外收入';

String? _preferred(List<Category> list, List<String> names) {
  for (final name in names) {
    if (list.any((c) => c.name == name)) return name;
  }
  return list.isEmpty ? null : list.last.name;
}

String buildAiPrompt(AiPromptInput input) {
  final today = toDateKey(input.today);
  final year = input.today.year;
  final fallback = fallbackExpenseCategory(input.expenseCategories);
  final refund = refundIncomeCategory(input.incomeCategories);

  String categoryLines(List<Category> list) => [
    for (final c in list)
      () {
        final subs = input.subcategories[c.id] ?? const [];
        return subs.isEmpty
            ? '- ${c.name}'
            : '- ${c.name}：${[for (final s in subs) s.name].join('、')}';
      }(),
  ].join('\n');

  String ids(String name) {
    final list = input.accountIdentifiers[name] ?? const [];
    return list.isEmpty ? '' : '（帳號末碼或識別文字：${list.join('、')}）';
  }

  final me = input.account;
  final others = input.otherAccounts.where((a) => a != me).toList();
  final counterpart = others.isEmpty
      ? '對方照截圖寫帳號或戶名（例如「822-****1234」）'
      : '對方盡量用【我的其他帳戶】裡的名稱，可以用括號裡的帳號末碼或識別文字比對；'
            '對不到的，照截圖寫帳號或戶名（例如「822-****1234」）';
  final accountList = others.isEmpty
      ? ''
      : '\n【我的其他帳戶】\n${[for (final a in others) '- $a${ids(a)}'].join('\n')}\n';

  return '''
請把我附上的截圖（銀行、信用卡、電子支付或發票的交易明細）整理成 CSV。
這批截圖是「$me」${ids(me)}的明細。

【輸出】
只輸出一個 ```csv 程式碼區塊，第一行固定是：
日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註
之後每筆交易一行。如果有看不清楚而略過的交易，在程式碼區塊後面用一句話告訴我。

【規則】
1. 日期寫成 $today 這種格式。截圖上沒有年份時用 $year 年；這樣會比今天（$today）晚的，用 ${year - 1} 年。民國年要換成西元年。
2. 類型只能是：支出、收入、轉帳。
3. 金額寫正整數（支出也寫正數），不要千分位、貨幣符號。外幣交易寫截圖上的台幣金額。
4. 帳戶一律寫「$me」，轉入帳戶留空白；轉帳照第 8 條。
5. 分類、子分類只能用下面清單裡的名稱，子分類可以留空白。判斷不出來時，分類寫「$fallback」、子分類留空白。
6. 退款、退貨、刷退、折讓（金額是負的那種）：類型寫「收入」，分類寫「$refund」，子分類留空白，備註寫「退款：」加上店名。
7. 信用卡帳單上的繳款、自動扣繳、上期餘額、本期應繳這類還款或合計的行不要列；利息、手續費、年費要列，當作支出。
8. 轉帳（分類、子分類留空白）：
   - 轉出（例如提款到現金、繳信用卡費、轉到我的其他帳戶）：類型寫「轉帳」，帳戶寫「$me」，轉入帳戶寫對方。
   - 從我自己的其他帳戶轉進來：類型也寫「轉帳」，帳戶寫對方，轉入帳戶寫「$me」。
   - $counterpart，不要自己猜是誰，我匯入時會自己對應。
   - 明顯是付款給商店、薪水入帳這類，照一般支出、收入記，不要寫成轉帳。
9. 備註寫店家或交易說明（照截圖上的文字）。欄位裡有逗號時，整個欄位用雙引號包起來。
10. 看不清楚的交易不要猜，整筆略過。

【支出分類】
${categoryLines(input.expenseCategories)}

【收入分類】
${categoryLines(input.incomeCategories)}
$accountList''';
}
