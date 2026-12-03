import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../data/tables.dart';

/// 收支顏色。台灣記帳 App 的慣例：支出紅、收入綠，轉帳用中性色。
///
/// 深色模式（階段 14）：深色背景上原本的深紅、深綠對比太低看不清楚，
/// 改用比較亮的紅、綠。所以要從 context 取得目前是淺色還是深色。
class AmountColors {
  static const expenseLight = Color(0xFFD84315);
  static const incomeLight = Color(0xFF2E7D32);
  static const expenseDark = Color(0xFFFF8A65);
  static const incomeDark = Color(0xFF81C784);

  static bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color expenseOf(BuildContext context) =>
      _dark(context) ? expenseDark : expenseLight;

  static Color incomeOf(BuildContext context) =>
      _dark(context) ? incomeDark : incomeLight;

  static Color of(BuildContext context, TransactionType type) => switch (type) {
    TransactionType.expense => expenseOf(context),
    TransactionType.income => incomeOf(context),
    TransactionType.transfer => Theme.of(context).colorScheme.onSurfaceVariant,
  };
}

/// 依類型加上正負號與顏色的金額：支出 `-$120`、收入 `+$50,000`、轉帳 `$3,000`。
/// 外幣帳戶的紀錄顯示外幣，例如 `-¥500`。
class AmountText extends StatelessWidget {
  const AmountText({
    super.key,
    required this.type,
    required this.amount,
    this.currency = twd,
    this.style,
  });

  final TransactionType type;

  /// [currency] 的儲存單位（見 core/currency.dart）。
  final int amount;
  final String currency;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final sign = switch (type) {
      TransactionType.expense => '-',
      TransactionType.income => '+',
      TransactionType.transfer => '',
    };
    return Text(
      '$sign${formatAmount(amount, currency, showSign: false)}',
      style: (style ?? const TextStyle()).copyWith(
        color: AmountColors.of(context, type),
        fontFeatures: const [FontFeature.tabularFigures()], // 數字等寬，上下對齊
      ),
    );
  }
}
