/// 匯入測試用的假資料（格式照 CWMoney 匯出的 CSV，內容是編的）。
library;

const cwHeader = '日期,類別,主分類,子分類,帳戶,專案,金額,匯率,小計,更新時間,地址,發票號碼,轉帳,備註';

/// CWMoney 的一列。[amount] 是原幣金額，[subtotal] 是換算後的台幣（預設相同）。
String cwRow(
  String date,
  String kind,
  String category,
  String sub,
  String account,
  String amount, {
  String? subtotal,
  String rate = '1.0',
  bool transfer = false,
  String note = '',
}) {
  final quotedNote =
      note.contains(',') || note.contains('\n') || note.contains('"')
      ? '"${note.replaceAll('"', '""')}"'
      : note;
  return [
    date,
    kind,
    category,
    sub,
    account,
    '無特別專案',
    amount,
    rate,
    subtotal ?? amount,
    date,
    '',
    '',
    transfer ? '是' : '否',
    quotedNote,
  ].join(',');
}

/// 一筆轉帳（CWMoney 的三列：轉出、轉入、手續費）。
List<String> cwTransfer(
  String date,
  String from,
  String to,
  String amount, {
  String fee = '0.0',
  String note = '',
}) => [
  cwRow(date, '支出', '', '', from, amount, transfer: true, note: note),
  cwRow(date, '收入', '', '', to, amount, transfer: true, note: note),
  cwRow(date, '支出', '金融&保險', '手續費', from, fee, transfer: true, note: note),
];

/// 標準的假檔案：新的在前（和 CWMoney 一樣）。
///
/// - 11/20 同一天兩筆一模一樣的午餐
/// - 11/15 轉帳 3,000（手續費 0 元）
/// - 11/10 轉帳 1,000（手續費 15 元）
/// - 11/05 薪水，備註有換行
/// - 10/31 外幣：500 日圓，換算 101.4 元
/// - 10/30 新的分類「寵物」，備註有逗號
/// - 10/29 「飲食」底下新的子分類「下午茶」
/// - 10/28 金額看不懂
/// - 10/27 只有一列的轉帳（不完整）
String cwSample({List<String> extraTop = const []}) => [
  '﻿$cwHeader',
  ...extraTop,
  cwRow('2026/11/20', '支出', '飲食', '午餐', '現金', '120.0', note: '便當'),
  cwRow('2026/11/20', '支出', '飲食', '午餐', '現金', '120.0', note: '便當'),
  ...cwTransfer('2026/11/15', '數位帳戶', '甲銀信用卡', '3000.0', note: '繳卡費'),
  ...cwTransfer('2026/11/10', '數位帳戶', '現金', '1000.0', fee: '15.0', note: '提款'),
  cwRow('2026/11/05', '收入', '主動收入', '薪資', '數位帳戶', '50000.0', note: '十一月\n薪水'),
  cwRow(
    '2026/10/31',
    '支出',
    '娛樂',
    '遊戲',
    '日幣帳戶',
    '500.0',
    subtotal: '101.4',
    rate: '0.2028',
  ),
  cwRow('2026/10/30', '支出', '寵物', '飼料', '甲銀信用卡', '800.0', note: '毛孩,飼料'),
  cwRow('2026/10/29', '支出', '飲食', '下午茶', '現金', '90.0'),
  cwRow('2026/10/28', '支出', '飲食', '早餐', '現金', 'abc'),
  cwRow('2026/10/27', '支出', '', '', '數位帳戶', '500.0', transfer: true),
].join('\r\n');
