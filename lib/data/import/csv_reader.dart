/// 把 CSV 文字拆成一列一列的欄位（RFC 4180）。
///
/// - 欄位可以用雙引號包起來；包起來的欄位裡可以有逗號、換行，
///   雙引號寫兩次（`""`）代表一個雙引號
/// - 換行可以是 CRLF（Windows、Excel）或 LF
/// - 開頭的 BOM（U+FEFF）會被拿掉
/// - 完全空白的列（例如檔案最後的換行）會被略過
///
/// 回傳的每一列附上它在試算表裡的「列號」（第一列是 1），
/// 備註裡有換行時，一筆資料會佔好幾行文字，但在試算表裡仍然是一列。
List<CsvRow> readCsv(String text) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final rows = <CsvRow>[];
  var fields = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var number = 0;

  void endField() {
    fields.add(field.toString());
    field.clear();
  }

  void endRow() {
    endField();
    number++;
    if (!(fields.length == 1 && fields.single.isEmpty)) {
      rows.add(CsvRow(number, fields));
    }
    fields = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == ',') {
      endField();
    } else if (c == '\r' || c == '\n') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      endRow();
    } else {
      field.write(c);
    }
  }
  if (field.isNotEmpty || fields.isNotEmpty) endRow();
  return rows;
}

/// CSV 的一列：列號（從 1 開始，和試算表一樣）和欄位。
class CsvRow {
  const CsvRow(this.number, this.fields);

  final int number;
  final List<String> fields;
}
