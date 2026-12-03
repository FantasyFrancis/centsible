import 'package:intl/intl.dart';

/// 金額一律用整數（新台幣元）儲存與計算，避免浮點數誤差（例如 0.1 + 0.2）。
final NumberFormat _thousands = NumberFormat('#,##0', 'zh_TW');

/// 1234567 → `1,234,567`；負數 → `-1,234`。
String formatMoney(int amount) => _thousands.format(amount);

/// 加上 `$` 的版本，例如 `$1,234`、`-$56`。
String formatMoneyWithSign(int amount) =>
    amount < 0 ? '-\$${formatMoney(-amount)}' : '\$${formatMoney(amount)}';

/// 月曆格子很窄，大金額用「萬」「億」縮短：
/// 980 → `980`；12,345 → `1.2萬`；50,000 → `5萬`；120,000,000 → `1.2億`。
/// 只取到小數點後一位，而且無條件捨去，避免 99,999 顯示成「10萬」誇大金額。
String formatCompact(int amount) {
  final sign = amount < 0 ? '-' : '';
  final n = amount.abs();
  String scaled(int unit, String suffix) {
    final tenths = n * 10 ~/ unit; // 整數運算，沒有浮點數誤差
    final whole = tenths ~/ 10;
    final decimal = tenths % 10;
    return decimal == 0 ? '$sign$whole$suffix' : '$sign$whole.$decimal$suffix';
  }

  if (n >= 100000000) return scaled(100000000, '億');
  if (n >= 10000) return scaled(10000, '萬');
  return '$sign${formatMoney(n)}';
}
