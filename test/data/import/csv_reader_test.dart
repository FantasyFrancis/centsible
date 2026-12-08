import 'package:centsible/data/import/csv_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<List<String>> fields(String text) => [
    for (final row in readCsv(text)) row.fields,
  ];

  test('一般的欄位，CRLF 和 LF 都可以', () {
    expect(fields('a,b,c\r\n1,2,3\n4,5,6'), [
      ['a', 'b', 'c'],
      ['1', '2', '3'],
      ['4', '5', '6'],
    ]);
  });

  test('雙引號包起來的欄位：逗號、換行、兩個雙引號', () {
    expect(fields('"a,b","第一行\r\n第二行","他說""好"""'), [
      ['a,b', '第一行\r\n第二行', '他說"好"'],
    ]);
  });

  test('拿掉開頭的 BOM；略過空白列；空欄位保留', () {
    expect(fields('﻿日期,備註\r\n\r\n2026-12-02,\r\n'), [
      ['日期', '備註'],
      ['2026-12-02', ''],
    ]);
  });

  test('列號照試算表算：備註有換行的那一列仍然只算一列', () {
    final rows = readCsv('標題\n"兩\n行"\n第三列');
    expect([for (final r in rows) r.number], [1, 2, 3]);
  });
}
