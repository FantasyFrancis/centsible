// 階段 13.1：圖表縱軸的刻度與數字寫法。
import 'package:centsible/features/stats/chart_axis.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('整數刻度', () {
    test('間隔是 1、2、2.5、5 乘上 10 的次方，包含 0', () {
      expect(niceScale(0, 3524), const AxisScale(0, 4000, 1000));
      expect(niceScale(0, 58000), const AxisScale(0, 60000, 20000));
      expect(niceScale(0, 800), const AxisScale(0, 800, 200));
      expect(niceScale(0, 11032), const AxisScale(0, 15000, 5000));
      expect(niceScale(0, 9000), const AxisScale(0, 10000, 2500));
    });

    test('有負數（存下是負的、負債）：下面也延伸到整數刻度', () {
      expect(
        niceScale(-158689, 712000),
        const AxisScale(-250000, 750000, 250000),
      );
      expect(niceScale(-300, 1000), const AxisScale(-500, 1000, 500));
    });

    test('只有正數時，最小值是 0，不會從中間開始', () {
      expect(niceScale(500000, 553311).min, 0);
    });

    test('全部是 0、金額很小', () {
      expect(niceScale(0, 0), const AxisScale(0, 100, 25));
      expect(niceScale(0, 3), const AxisScale(0, 3, 1));
    });

    test('刻度清單沒有浮點數誤差', () {
      expect(const AxisScale(0, 1, 0.25).ticks, [0, 0.25, 0.5, 0.75, 1]);
      expect(niceScale(-300, 1000).ticks, [-500, 0, 500, 1000]);
    });
  });

  test('縱軸的數字：千、萬、億', () {
    expect(formatAxisAmount(0), '0');
    expect(formatAxisAmount(500), '500');
    expect(formatAxisAmount(5000), '5千');
    expect(formatAxisAmount(2500), '2.5千');
    expect(formatAxisAmount(1250), '1.25千');
    expect(formatAxisAmount(15000), '1.5萬');
    expect(formatAxisAmount(125000), '12.5萬');
    expect(formatAxisAmount(750000), '75萬');
    expect(formatAxisAmount(-250000), '-25萬');
    expect(formatAxisAmount(120000000), '1.2億');
  });

  test('長條上的數值：一位小數', () {
    expect(formatBarLabel(9593), '9.6千');
    expect(formatBarLabel(12977), '1.3萬');
    expect(formatBarLabel(850), '850');
    expect(formatBarLabel(2000), '2千');
    expect(formatBarLabel(-1500), '-1.5千');
  });
}
