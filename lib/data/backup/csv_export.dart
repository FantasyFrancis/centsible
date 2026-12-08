import '../../core/currency.dart';
import '../daos/transactions_dao.dart';
import '../tables.dart';

/// CSV 的欄位。階段 9 的「上帳了 CSV 匯入」也會用同樣的格式，匯出的檔案可以匯回來。
///
/// 金額是帳戶幣別的金額（外幣可能有小數）。最後的「轉入金額」（0.10.0 新增）
/// 只有不同幣別的帳戶之間轉帳才有值，其他紀錄是空白。
const csvHeader = ['日期', '類型', '分類', '子分類', '帳戶', '轉入帳戶', '金額', '備註', '轉入金額'];

const _typeNames = {
  TransactionType.expense: '支出',
  TransactionType.income: '收入',
  TransactionType.transfer: '轉帳',
};

/// 把紀錄轉成 CSV 文字。
///
/// - 開頭加上 BOM（U+FEFF）：Excel 看到它才知道檔案是 UTF-8，中文才不會變亂碼。
/// - 換行用 CRLF（\r\n）：CSV 的標準（RFC 4180）規定的寫法，Excel 也是這樣存。
/// - 金額一律是正數，由「類型」欄分辨支出或收入。
String transactionsToCsv(List<TransactionDetails> rows) {
  final buffer = StringBuffer('﻿')
    ..write(csvHeader.map(csvField).join(','))
    ..write('\r\n');
  for (final row in rows) {
    final e = row.entry;
    final fields = [
      e.occurredOn,
      _typeNames[e.type]!,
      row.category?.name ?? '',
      row.subcategory?.name ?? '',
      row.account.name,
      row.toAccount?.name ?? '',
      plainAmount(e.amount, row.account.currency),
      e.note,
      e.toAmount == null || row.toAccount == null
          ? ''
          : plainAmount(e.toAmount!, row.toAccount!.currency),
    ];
    buffer
      ..write(fields.map(csvField).join(','))
      ..write('\r\n');
  }
  return buffer.toString();
}

/// 把一個值寫成 CSV 的一個欄位。
///
/// 內容有逗號、雙引號或換行時，整個欄位要用雙引號包起來，
/// 裡面的雙引號寫兩次。例如 `他說"好"` 寫成 `"他說""好"""`。
///
/// 以 = + - @ 開頭的文字，Excel 會當成公式執行。
/// 前面加一個單引號，Excel 就會當成一般文字顯示（單引號本身不會顯示）。
String csvField(String value) {
  var text = value;
  if (text.isNotEmpty && '=+-@'.contains(text[0])) text = "'$text";
  final needsQuotes =
      text.contains(',') ||
      text.contains('"') ||
      text.contains('\n') ||
      text.contains('\r');
  return needsQuotes ? '"${text.replaceAll('"', '""')}"' : text;
}
