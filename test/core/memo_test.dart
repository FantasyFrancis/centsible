// 階段 14：記住上一次的計算結果。
import 'package:centsible/core/memo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('輸入一樣時不重算，任何一個輸入改變就重算', () {
    final memo = Memo<int>();
    final entries = [1, 2, 3];
    var calls = 0;
    int sum(List<int> list, int extra) {
      calls++;
      return list.fold(extra, (a, b) => a + b);
    }

    expect(memo([entries, 0], () => sum(entries, 0)), 6);
    expect(memo([entries, 0], () => sum(entries, 0)), 6);
    expect(calls, 1);

    // 其他輸入改變（值不同）
    expect(memo([entries, 10], () => sum(entries, 10)), 16);
    expect(calls, 2);

    // 內容相同但是另一份清單：資料庫變動後 Riverpod 會給新的清單，要重算
    final fresh = [1, 2, 3];
    expect(memo([fresh, 10], () => sum(fresh, 10)), 16);
    expect(calls, 3);
    expect(memo.computeCount, 3);
  });

  test('值相等的輸入（日期、列舉）算一樣', () {
    final memo = Memo<String>();
    var calls = 0;
    String f() => '${++calls}';
    memo([DateTime(2026, 12), null], f);
    memo([DateTime(2026, 12), null], f);
    expect(calls, 1);
    memo([DateTime(2026, 11), null], f);
    expect(calls, 2);
  });
}
