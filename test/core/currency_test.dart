import 'package:centsible/core/currency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatAmount', () {
    test('台幣：整數、千分位', () {
      expect(formatAmount(1234, 'TWD'), r'$1,234');
      expect(formatAmount(-500, 'TWD'), r'-$500');
      expect(formatAmount(-500, 'TWD', showSign: false), r'$500');
    });

    test('外幣：儲存單位是分；整數不顯示 .00', () {
      expect(formatAmount(1200000, 'JPY'), '¥12,000');
      expect(formatAmount(123456, 'JPY'), '¥1,234.56');
      expect(formatAmount(-1050, 'USD'), r'-US$10.50');
    });
  });

  group('plainAmount / parseAmount', () {
    test('台幣只接受整數', () {
      expect(parseAmount('1,234', 'TWD'), 1234);
      expect(parseAmount('-5000', 'TWD'), -5000);
      expect(parseAmount('12.5', 'TWD'), isNull);
      expect(parseAmount('abc', 'TWD'), isNull);
      expect(plainAmount(-5000, 'TWD'), '-5000');
    });

    test('外幣最多兩位小數，來回轉換不變', () {
      expect(parseAmount('1234.56', 'JPY'), 123456);
      expect(parseAmount('12.5', 'USD'), 1250);
      expect(parseAmount('-3', 'USD'), -300);
      expect(parseAmount('1.234', 'USD'), isNull);
      for (final v in [123456, 1250, -300, 5, 0]) {
        expect(parseAmount(plainAmount(v, 'JPY'), 'JPY'), v);
      }
      expect(plainAmount(1250, 'USD'), '12.50');
      expect(plainAmount(5, 'USD'), '0.05');
    });
  });

  test('toTwd：依匯率換算並四捨五入', () {
    expect(toTwd(1200000, 'JPY', 0.21), 2520);
    expect(toTwd(1000, 'USD', 32.15), 322); // 10 × 32.15 = 321.5
    expect(toTwd(1234, 'TWD', 99), 1234);
  });

  test('formatRate 去掉多餘的 0', () {
    expect(formatRate(0.21), '0.21');
    expect(formatRate(30), '30');
    expect(formatRate(0.2045), '0.2045');
  });
}
