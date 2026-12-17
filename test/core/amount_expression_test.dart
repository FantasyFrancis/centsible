import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:centsible/core/amount_expression.dart';

void main() {
  int? twd(String s, {bool lenient = false}) =>
      evaluateAmount(s, 'TWD', lenient: lenient).value;
  String? err(String s, [String code = 'TWD']) => evaluateAmount(s, code).error;

  group('算式（階段 19）', () {
    test('單一數字', () {
      expect(twd('155'), 155);
      expect(twd('1,234'), 1234);
    });

    test('加減乘除，先乘除後加減', () {
      expect(twd('120+35'), 155);
      expect(twd('500−120'), 380);
      expect(twd('85×2−20'), 150);
      expect(twd('20+85×2'), 190);
      expect(twd('100÷4'), 25);
      expect(twd('10−2−3'), 5);
    });

    test('實體鍵盤的 - * / 也看得懂', () {
      expect(twd('100-20'), 80);
      expect(twd('3*4'), 12);
      expect(twd('9/3'), 3);
    });

    test('台幣四捨五入到元', () {
      expect(twd('1000÷3'), 333);
      expect(twd('1000÷6'), 167);
      expect(twd('5÷2'), 3);
    });

    test('外幣到分，四捨五入', () {
      expect(evaluateAmount('12.5', 'JPY').value, 1250);
      expect(evaluateAmount('10÷3', 'USD').value, 333);
      expect(evaluateAmount('0.1+0.2', 'USD').value, 30);
      expect(evaluateAmount('10.7×0.25', 'USD').value, 268);
      expect(evaluateAmount('.5', 'USD').value, 50);
    });

    test('錯誤訊息', () {
      expect(err(''), '請輸入金額');
      expect(err('120+'), '算式不完整');
      expect(err('+120'), '算式不完整');
      expect(err('1++2'), '算式不完整');
      expect(err('5÷0'), '不能除以 0');
      expect(err('100−100'), '金額必須大於 0');
      expect(err('50−80'), '金額必須大於 0');
      expect(err('0'), '金額必須大於 0');
      expect(err('12.5'), '台幣只能輸入整數');
      expect(err('1.234', 'USD'), '小數最多兩位');
      expect(err('999999999+1'), '金額太大');
      expect(twd('999999999'), 999999999);
    });

    test('lenient：忽略最後多打的符號', () {
      expect(twd('120+', lenient: true), 120);
      expect(twd('120+35×', lenient: true), 155);
      expect(evaluateAmount('+', 'TWD', lenient: true).error, '請輸入金額');
    });

    test('括號（1.4.1）', () {
      expect(twd('(120+35)×2'), 310);
      expect(twd('2×(3+4)'), 14);
      expect(twd('((1+2)×(3+4))'), 21);
      expect(twd('100−(20+30)'), 50);
      expect(twd('(1000÷3)×3'), 1000); // 括號裡不捨入，捨入只在按「=」時
    });

    test('括號沒有配對：一律報錯，不自動補', () {
      expect(err('(120+35'), '括號沒有配對');
      expect(err('120+35)'), '括號沒有配對');
      expect(err(')('), '括號沒有配對');
      expect(err('()'), '算式不完整');
      expect(err('2(3)'), '算式不完整'); // 計算機鍵盤會自動補 ×
      expect(evaluateAmount('(120+35', 'TWD', lenient: true).error, '括號沒有配對');
    });

    test('lenient 也忽略最後多打的左括號', () {
      expect(twd('120×(', lenient: true), 120);
      expect(twd('(120+35)×(', lenient: true), 155);
    });

    test('負號：中間結果可以是負的，最後要大於 0', () {
      expect(twd('−50+80'), 30);
      expect(twd('(−20+100)×2'), 160);
      expect(twd('5×−3+20'), 5);
      expect(err('−50'), '金額必須大於 0');
    });

    test('allowNonPositive：「=」可以得到 0 或負數', () {
      AmountResult eq(String s) =>
          evaluateAmount(s, 'TWD', allowNonPositive: true);
      expect(eq('100−150').value, -50);
      expect(eq('100−100').value, 0);
      expect(eq('1000÷3').value, 333);
      expect(eq('5÷0').error, '不能除以 0');
      expect(eq('−999999999−1').error, '金額太大');
    });

    test('hasAmountOperator', () {
      expect(hasAmountOperator('(155'), isTrue);
      expect(hasAmountOperator('−50'), isFalse);
      expect(hasAmountOperator('120'), isFalse);
      expect(hasAmountOperator('120+3'), isTrue);
      expect(hasAmountOperator('5-2'), isTrue);
    });
  });

  group('AmountExpressionFormatter', () {
    TextEditingValue fmt(String text, {int decimals = 0}) =>
        AmountExpressionFormatter(decimals: decimals).formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );

    test('換掉實體鍵盤的符號、濾掉其他字', () {
      expect(fmt('12-3*4/2').text, '12−3×4÷2');
      expect(fmt('12a,b3').text, '123');
      expect(fmt('(1+2)').text, '(1+2)');
      expect(fmt('1.5').text, '15');
      expect(fmt('1.5', decimals: 2).text, '1.5');
    });

    test('太長的不接受', () {
      final old = const TextEditingValue(text: '1');
      final next = AmountExpressionFormatter(decimals: 0)
          .formatEditUpdate(old, TextEditingValue(text: '1' * 41));
      expect(next.text, '1');
    });
  });
}
