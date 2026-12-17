import 'package:flutter/services.dart';

import 'currency.dart';

/// 金額欄的算式：`120+35`、`1000÷3`、`85×2−20`、`(120+35)×2`。
///
/// 新增紀錄的計算機鍵盤（階段 19）用。輸入框裡存的是算式本身，
/// 儲存時才算出結果；只有數字（沒有運算符號）時，結果就是那個數字。
/// 1.4.1 加上括號，以及「=」：先算出結果，再拿結果繼續算。
///
/// 運算符號一律存成 `+ − × ÷`（減號是 U+2212，不是連字號），
/// 實體鍵盤打的 `- * /` 由 [AmountExpressionFormatter] 換過來。
/// 減號也可以當負號用：`−50`、`(−20+100)`（按「=」得到負數之後會出現）。
const amountOperators = ['+', '−', '×', '÷'];

/// 算出來的結果：[value] 是儲存單位（台幣元、外幣分，見 [Currency]）；
/// 算不出來時 [value] 是 null，[error] 是要顯示給使用者的原因。
typedef AmountResult = ({int? value, String? error});

/// 整數部分最多 9 位（999,999,999），和原本的金額欄一樣。
const _maxWhole = 999999999;

/// 算式裡有沒有運算符號或括號（只有一個數字時，不必顯示「= 結果」）。
bool hasAmountOperator(String text) {
  final t = _normalize(text);
  return t.contains('(') ||
      t.contains(')') ||
      amountOperators.any((op) => t.lastIndexOf(op) > 0);
}

/// 算出 [text] 的金額。
///
/// [lenient] 為 true 時忽略最後多打的運算符號和左括號（`120+` 當成 `120`），
/// 用在一邊打一邊顯示結果；儲存時用預設的 false，算式不完整就報錯。
/// 括號沒有配對時一律報錯（不自動補上）。
///
/// [allowNonPositive] 為 true 時結果可以是 0 或負數：計算機的「=」用，
/// 中間結果是負的也可以繼續算；儲存時要大於 0。
AmountResult evaluateAmount(
  String text,
  String code, {
  bool lenient = false,
  bool allowNonPositive = false,
}) {
  final currency = currencyOf(code);
  var t = _normalize(text).replaceAll(',', '').replaceAll(' ', '');
  if (lenient) {
    while (t.isNotEmpty &&
        (amountOperators.contains(t[t.length - 1]) || t.endsWith('('))) {
      t = t.substring(0, t.length - 1);
    }
  }
  if (t.isEmpty) return (value: null, error: '請輸入金額');

  final parser = _Parser(t, currency);
  final double total;
  try {
    total = parser.parse();
  } on _ExpressionError catch (e) {
    return (value: null, error: e.message);
  }

  // 換成儲存單位，四捨五入到幣別的最小單位（台幣到元、外幣到分）。
  // 先四捨五入到 6 位小數，消掉 0.1+0.2 這類浮點數的尾巴，免得 2.675 被捨成 2.67。
  final units = ((total * currency.scale * 1e6).round() / 1e6).round();
  if (units.abs() > _maxWhole * currency.scale) {
    return (value: null, error: '金額太大');
  }
  if (units <= 0 && !allowNonPositive) {
    return (value: null, error: '金額必須大於 0');
  }
  return (value: units, error: null);
}

class _ExpressionError implements Exception {
  const _ExpressionError(this.message);
  final String message;
}

/// 遞迴下降解析：
/// ```
/// 算式 = 項 { (+ | −) 項 }
/// 項   = 因子 { (× | ÷) 因子 }
/// 因子 = − 因子 | 數字 | ( 算式 )
/// ```
/// 先乘除後加減、括號優先，都由這個結構自然做到。
class _Parser {
  _Parser(this.text, this.currency);

  final String text;
  final Currency currency;
  int _pos = 0;

  static const _incomplete = _ExpressionError('算式不完整');
  static const _unbalanced = _ExpressionError('括號沒有配對');

  double parse() {
    // 先檢查括號配對，錯誤訊息才明確（不然「(120+35」只會說算式不完整）。
    var depth = 0;
    for (final ch in text.split('')) {
      if (ch == '(') depth++;
      if (ch == ')') depth--;
      if (depth < 0) throw _unbalanced;
    }
    if (depth != 0) throw _unbalanced;
    final value = _expression();
    if (_pos != text.length) throw _incomplete;
    return value;
  }

  String? get _peek => _pos < text.length ? text[_pos] : null;

  double _expression() {
    var value = _term();
    while (_peek == '+' || _peek == '−') {
      final op = text[_pos++];
      final right = _term();
      value = op == '+' ? value + right : value - right;
    }
    return value;
  }

  double _term() {
    var value = _factor();
    while (_peek == '×' || _peek == '÷') {
      final op = text[_pos++];
      final right = _factor();
      if (op == '×') {
        value *= right;
      } else {
        if (right == 0) throw const _ExpressionError('不能除以 0');
        value /= right;
      }
    }
    return value;
  }

  double _factor() {
    final ch = _peek;
    if (ch == '−') {
      _pos++;
      return -_factor();
    }
    if (ch == '(') {
      _pos++;
      final value = _expression();
      if (_peek != ')') throw _incomplete;
      _pos++;
      return value;
    }
    final start = _pos;
    while (_peek != null && RegExp(r'[0-9.]').hasMatch(_peek!)) {
      _pos++;
    }
    if (start == _pos) throw _incomplete;
    final n = _number(text.substring(start, _pos), currency);
    if (n == null) throw _ExpressionError(_badNumber(currency));
    return n;
  }
}

String _badNumber(Currency currency) =>
    currency.decimals == 0 ? '台幣只能輸入整數' : '小數最多兩位';

/// 一個數字（顯示單位，例如 12.5 日圓）。小數位數超過幣別允許的回傳 null。
double? _number(String s, Currency currency) {
  final pattern = currency.decimals == 0
      ? RegExp(r'^\d+$')
      : RegExp(r'^(\d+(\.\d{0,2})?|\.\d{1,2})$');
  if (!pattern.hasMatch(s)) return null;
  return double.parse(s.endsWith('.') ? '${s}0' : s);
}

String _normalize(String text) => text
    .replaceAll('-', '−')
    .replaceAll('*', '×')
    .replaceAll('x', '×')
    .replaceAll('X', '×')
    .replaceAll('/', '÷');

/// 金額欄的輸入過濾：只留下數字、小數點（外幣）、四個運算符號和括號，
/// 實體鍵盤打的 `- * /` 換成 `− × ÷`。長度上限 40 個字，夠寫一般的算式。
class AmountExpressionFormatter extends TextInputFormatter {
  AmountExpressionFormatter({required this.decimals});

  final int decimals;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final allowed = decimals == 0
        ? RegExp(r'[0-9+−×÷()]')
        : RegExp(r'[0-9.+−×÷()]');
    final normalized = _normalize(newValue.text);
    final buffer = StringBuffer();
    for (final ch in normalized.split('')) {
      if (allowed.hasMatch(ch)) buffer.write(ch);
    }
    final text = buffer.toString();
    if (text.length > 40) return oldValue;
    if (text == newValue.text) return newValue;
    // 有字被換掉或濾掉時，游標放到最後（算式通常是從後面一直打下去）。
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
