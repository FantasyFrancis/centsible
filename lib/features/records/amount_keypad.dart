import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/amount_expression.dart';
import '../../core/currency.dart';

/// 新增紀錄的計算機鍵盤（階段 19；1.4.1 加上括號和「=」）。
///
/// ```
///  7   8   9   ÷   (
///  4   5   6   ×   )
///  1   2   3   −   =
///  00  0   ⌫   +   =
/// ```
/// 直接改 [controller] 的文字，和用實體鍵盤打字一樣經過 [AmountExpressionFormatter]。
/// 台幣沒有小數，左下角的鍵是「00」；外幣是小數點。長按刪除鍵清空。
///
/// 「=」把算式換成結果（四捨五入到幣別的最小單位），可以拿結果繼續算：
/// 接著按 + − × ÷ 是接著結果算，按數字或左括號是重新開始（和一般計算機一樣）。
/// 算不出來時（例如括號沒有配對）用 [onError] 告訴表單，顯示在金額欄下面。
class AmountKeypad extends StatefulWidget {
  const AmountKeypad({
    super.key,
    required this.controller,
    required this.currencyCode,
    required this.onError,
  });

  final TextEditingController controller;
  final String currencyCode;

  /// 按「=」算不出來時的原因；按其他鍵時傳 null（清掉錯誤）。
  final ValueChanged<String?> onError;

  @override
  State<AmountKeypad> createState() => _AmountKeypadState();
}

class _AmountKeypadState extends State<AmountKeypad> {
  /// 剛按完「=」時金額欄的文字。之後還是這個文字（沒有被改過），
  /// 按數字就重新開始，不接在結果後面。
  String? _evaluated;

  TextEditingController get _controller => widget.controller;
  int get _decimals => currencyOf(widget.currencyCode).decimals;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget keyBox(
      String id,
      Widget label, {
      required VoidCallback onTap,
      VoidCallback? onLongPress,
      Color? color,
      Color? textColor,
      String? semantics,
      double height = 48,
    }) {
      return Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: color ?? scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: Key('key-$id'),
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              HapticFeedback.selectionClick();
              if (id != 'equals') widget.onError(null);
              onTap();
            },
            onLongPress: onLongPress,
            child: Semantics(
              button: true,
              label: semantics,
              excludeSemantics: semantics != null,
              child: SizedBox(
                height: height,
                child: Center(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      fontSize: 22,
                      color: textColor ?? scheme.onSurface,
                    ),
                    child: FittedBox(child: label),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final accent = scheme.secondaryContainer;
    final onAccent = scheme.onSecondaryContainer;
    Widget digit(String d) =>
        Expanded(child: keyBox(d, Text(d), onTap: () => _digit(d)));
    Widget op(String o, String name) => Expanded(
      child: keyBox(
        name,
        Text(o),
        color: accent,
        textColor: onAccent,
        semantics: name,
        onTap: () => _operator(o),
      ),
    );

    final extra = _decimals == 0 ? '00' : '.';
    return Container(
      color: scheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [digit('7'), digit('8'), digit('9'), op('÷', '除')],
                ),
                Row(
                  children: [digit('4'), digit('5'), digit('6'), op('×', '乘')],
                ),
                Row(
                  children: [digit('1'), digit('2'), digit('3'), op('−', '減')],
                ),
                Row(
                  children: [
                    Expanded(
                      child: keyBox(
                        extra == '.' ? 'dot' : '00',
                        Text(extra),
                        semantics: extra == '.' ? '小數點' : null,
                        onTap: () => _digit(extra),
                      ),
                    ),
                    digit('0'),
                    Expanded(
                      child: keyBox(
                        'backspace',
                        const Icon(Icons.backspace_outlined),
                        color: accent,
                        textColor: onAccent,
                        semantics: '刪除',
                        onTap: _backspace,
                        onLongPress: () {
                          widget.onError(null);
                          _controller.clear();
                        },
                      ),
                    ),
                    op('+', '加'),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                keyBox(
                  'open',
                  const Text('('),
                  color: accent,
                  textColor: onAccent,
                  semantics: '左括號',
                  onTap: _open,
                ),
                keyBox(
                  'close',
                  const Text(')'),
                  color: accent,
                  textColor: onAccent,
                  semantics: '右括號',
                  onTap: _close,
                ),
                // 「=」佔兩格高，和一般計算機一樣在右下角。
                keyBox(
                  'equals',
                  const Text('='),
                  color: scheme.primary,
                  textColor: scheme.onPrimary,
                  semantics: '等於',
                  height: 48 * 2 + 6,
                  onTap: _equals,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 剛按完「=」、結果還沒被改過。
  bool get _fresh => _evaluated != null && _controller.text == _evaluated;

  /// 目前的游標位置；還沒有游標（例如從來沒點過）時放在最後。
  (int, int) _range() {
    final sel = _controller.selection;
    final len = _controller.text.length;
    if (!sel.isValid) return (len, len);
    return (sel.start.clamp(0, len), sel.end.clamp(0, len));
  }

  /// 游標前面那個字；在最前面時是 null。
  String? _before() {
    final (start, _) = _range();
    return start == 0 ? null : _controller.text[start - 1];
  }

  void _replace(int start, int end, String insert) {
    final old = _controller.value;
    final text = old.text.replaceRange(start, end, insert);
    final next = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _controller.value = AmountExpressionFormatter(decimals: _decimals)
        .formatEditUpdate(old, next);
  }

  void _insert(String s) {
    final (start, end) = _range();
    _replace(start, end, s);
  }

  /// 整個換成 [s]（按完「=」之後重新開始）。
  void _restart(String s) {
    _evaluated = null;
    _replace(0, _controller.text.length, s);
  }

  /// 數字、00、小數點。接在右括號後面時自動補 ×：`(1+2)3` → `(1+2)×3`。
  void _digit(String d) {
    if (_fresh) return _restart(d);
    _insert(_before() == ')' ? '×$d' : d);
  }

  /// 左括號。接在數字或右括號後面時自動補 ×：`2(` → `2×(`。
  void _open() {
    if (_fresh) return _restart('(');
    final before = _before();
    final needsTimes =
        before != null && (RegExp(r'[0-9.]').hasMatch(before) || before == ')');
    _insert(needsTimes ? '×(' : '(');
  }

  /// 右括號：前面要有還沒關的左括號，而且緊接在數字或右括號後面，不然不理它。
  void _close() {
    final (start, _) = _range();
    final head = _controller.text.substring(0, start);
    final open = '('.allMatches(head).length - ')'.allMatches(head).length;
    final before = _before();
    if (open <= 0 || before == null) return;
    if (!RegExp(r'[0-9.)]').hasMatch(before)) return;
    _evaluated = null;
    _insert(')');
  }

  /// 運算符號：
  /// - 前一個字已經是符號：換成新的（按錯可以直接改）
  /// - 開頭或左括號後面：只能打 −（負號）
  /// 按完「=」之後按符號，是接著結果繼續算。
  void _operator(String o) {
    _evaluated = null;
    final (start, end) = _range();
    final before = _before();
    if (before == null || before == '(') {
      if (o == '−') _insert(o);
      return;
    }
    if (amountOperators.contains(before)) {
      // 「(−」的負號被換掉會變成「(+」，不合理；這時不換。
      final twoBack = start >= 2 ? _controller.text[start - 2] : null;
      if (twoBack == null || twoBack == '(') return;
      _replace(start - 1, end, o);
    } else {
      _replace(start, end, o);
    }
  }

  void _backspace() {
    _evaluated = null;
    final (start, end) = _range();
    if (start != end) {
      _replace(start, end, '');
    } else if (start > 0) {
      _replace(start - 1, start, '');
    }
  }

  /// 「=」：把算式換成結果。結果可以是 0 或負數（還要繼續算的話），儲存時才要大於 0。
  void _equals() {
    final text = _controller.text;
    if (text.isEmpty) return;
    final result = evaluateAmount(
      text,
      widget.currencyCode,
      allowNonPositive: true,
    );
    final value = result.value;
    if (value == null) {
      widget.onError(result.error);
      return;
    }
    widget.onError(null);
    _restart(plainAmount(value, widget.currencyCode));
    _evaluated = _controller.text;
  }
}
