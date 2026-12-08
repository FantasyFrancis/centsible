import 'package:intl/intl.dart';

import '../data/database.dart';
import 'money.dart';

/// 幣別。
///
/// ## 金額的單位
///
/// 資料庫的金額一律是整數，避免浮點數誤差：
/// - 台幣：單位是「元」，和以前完全一樣（[decimals] = 0）
/// - 外幣：單位是「分」，也就是金額 × 100（[decimals] = 2），才能記 1,234.56 這種金額
///
/// 日圓、韓元平常沒有小數，但原本的 App 匯出的外幣金額有小數，所以外幣一律保留兩位。
class Currency {
  const Currency(this.code, this.name, this.symbol);

  final String code;
  final String name;
  final String symbol;

  int get decimals => code == twd ? 0 : 2;

  /// 1 個顯示單位等於幾個儲存單位：台幣 1、外幣 100。
  int get scale => decimals == 0 ? 1 : 100;

  String get label => '$name（$code）';
}

const twd = 'TWD';

const currencies = [
  Currency('TWD', '台幣', r'$'),
  Currency('JPY', '日圓', '¥'),
  Currency('USD', '美金', r'US$'),
  Currency('CNY', '人民幣', 'CN¥'),
  Currency('HKD', '港幣', r'HK$'),
  Currency('EUR', '歐元', '€'),
  Currency('KRW', '韓元', '₩'),
  Currency('GBP', '英鎊', '£'),
  Currency('AUD', '澳幣', r'A$'),
  Currency('SGD', '新加坡幣', r'S$'),
  Currency('THB', '泰銖', '฿'),
];

Currency currencyOf(String code) =>
    currencies.firstWhere((c) => c.code == code, orElse: () => currencies[0]);

final NumberFormat _twoDecimals = NumberFormat('#,##0.00', 'zh_TW');

/// 依幣別顯示金額：台幣 `$1,234`；日圓 `¥12,000`、`¥1,234.56`。
/// [amount] 是儲存單位（見 [Currency]）。小數是 .00 時不顯示。
String formatAmount(int amount, String code, {bool showSign = true}) {
  final currency = currencyOf(code);
  final sign = amount < 0 && showSign ? '-' : '';
  final n = amount.abs();
  final String number;
  if (currency.decimals == 0 || n % currency.scale == 0) {
    number = formatMoney(n ~/ currency.scale);
  } else {
    number = _twoDecimals.format(n / currency.scale);
  }
  return '$sign${currency.symbol}$number';
}

/// 輸入框裡的寫法（不加千分位、不加符號）：`1234`、`1234.56`、`-500`。
String plainAmount(int amount, String code) {
  final currency = currencyOf(code);
  if (currency.decimals == 0) return '$amount';
  final sign = amount < 0 ? '-' : '';
  final n = amount.abs();
  final whole = n ~/ 100;
  final cents = n % 100;
  return cents == 0
      ? '$sign$whole'
      : '$sign$whole.${cents.toString().padLeft(2, '0')}';
}

/// 把輸入的文字轉成儲存單位。看不懂、或小數位數超過幣別允許的，回傳 null。
/// 接受千分位逗號：`1,234.5` → 日圓 123450。
int? parseAmount(String text, String code) {
  final t = text.replaceAll(',', '').trim();
  final currency = currencyOf(code);
  final pattern = currency.decimals == 0
      ? RegExp(r'^-?\d+$')
      : RegExp(r'^-?\d+(\.\d{1,2})?$');
  if (!pattern.hasMatch(t)) return null;
  if (currency.decimals == 0) return int.tryParse(t);
  final negative = t.startsWith('-');
  final parts = t.replaceFirst('-', '').split('.');
  final cents = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
  final value = int.parse(parts[0]) * 100 + int.parse(cents);
  return negative ? -value : value;
}

/// 外幣金額換算成台幣（元，四捨五入）。台幣直接回傳。
int toTwd(int amount, String code, double rate) {
  if (code == twd) return amount;
  return (amount / currencyOf(code).scale * rate).round();
}

extension AccountCurrency on Account {
  bool get isForeign => currency != twd;

  /// 這個帳戶的金額換算成台幣。
  int twdValue(int amount) => toTwd(amount, currency, exchangeRate);

  String format(int amount) => formatAmount(amount, currency);
}

/// 匯率的顯示：0.21 → `0.21`；0.2 → `0.2`；30.5 → `30.5`。
String formatRate(double rate) {
  var text = rate.toStringAsFixed(6);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  return text.endsWith('.') ? text.substring(0, text.length - 1) : text;
}
