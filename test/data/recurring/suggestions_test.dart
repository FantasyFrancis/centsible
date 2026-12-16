import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 3);
  var nextId = 1;

  TransactionEntry entry(
    String date,
    int amount, {
    TransactionType type = TransactionType.expense,
    int account = 1,
    int? toAccount,
    int? category = 10,
    int? sub,
    String note = '',
  }) => TransactionEntry(
    id: nextId++,
    type: type,
    amount: amount,
    accountId: account,
    toAccountId: toAccount,
    categoryId: type == TransactionType.transfer ? null : category,
    subcategoryId: sub,
    occurredOn: date,
    note: note,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  /// 從 [fromMonth] 到 2026-11，每個月 [day] 號一筆。
  List<TransactionEntry> monthly(
    int day,
    int amount, {
    int fromMonth = 1,
    String note = '',
    TransactionType type = TransactionType.expense,
    int? toAccount,
    List<int>? amounts,
  }) => [
    for (var m = fromMonth; m <= 11; m++)
      entry(
        '2026-${m.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
        amounts == null ? amount : amounts[(m - fromMonth) % amounts.length],
        note: note,
        type: type,
        toAccount: toAccount,
      ),
  ];

  test('每個月同一天、同樣的備註：找得到', () {
    final result = suggestRecurring(
      monthly(5, 390, note: 'Netflix'),
      const [],
      today,
    );
    final s = result.single;
    expect(s.note, 'Netflix');
    expect(s.day, 5);
    expect(s.amount, 390);
    expect(s.months, 11);
    expect(s.amountVaries, isFalse);
  });

  test('日期前後差幾天也算；金額每次不同時標出來', () {
    final days = [3, 5, 6, 4, 5, 5, 7, 5, 4, 5, 6];
    final list = [
      for (var m = 1; m <= 11; m++)
        entry(
          '2026-${m.toString().padLeft(2, '0')}-0${days[m - 1]}',
          1000 + m * 37,
          note: '電費',
        ),
    ];
    final s = suggestRecurring(list, const [], today).single;
    expect(s.day, 5);
    expect(s.amountVaries, isTrue);
  });

  test('一個月很多次的（午餐）不算', () {
    final list = [
      for (var m = 1; m <= 11; m++)
        for (final day in [3, 10, 17, 24])
          entry('2026-${m.toString().padLeft(2, '0')}-$day', 120),
    ];
    expect(suggestRecurring(list, const [], today), isEmpty);
  });

  test('日期亂跳的不算', () {
    final days = [1, 15, 28, 7, 20, 3, 25, 11, 18, 2, 27];
    final list = [
      for (var m = 1; m <= 11; m++)
        entry(
          '2026-${m.toString().padLeft(2, '0')}-${days[m - 1].toString().padLeft(2, '0')}',
          500,
        ),
    ];
    expect(suggestRecurring(list, const [], today), isEmpty);
  });

  test('少於 4 個月、或已經停掉（最近 45 天沒出現）的不算', () {
    expect(
      suggestRecurring(monthly(5, 100, fromMonth: 9), const [], today),
      isEmpty,
    );
    final stopped = [
      for (var m = 1; m <= 8; m++) entry('2026-0$m-05', 100, note: '舊訂閱'),
    ];
    expect(suggestRecurring(stopped, const [], today), isEmpty);
  });

  test('每個月月底：建議成「月底」', () {
    final ends = ['01-31', '02-28', '03-31', '04-30', '05-31', '06-30'];
    final list = [
      for (final md in ends) entry('2026-$md', 9000, note: '房租'),
      for (final md in ['07-31', '08-31', '09-30', '10-31', '11-30'])
        entry('2026-$md', 9000, note: '房租'),
    ];
    expect(suggestRecurring(list, const [], today).single.day, 0);
  });

  test('轉帳也找得到；已經有固定收支的不再建議', () {
    final list = monthly(2, 5000, type: TransactionType.transfer, toAccount: 2);
    expect(suggestRecurring(list, const [], today), hasLength(1));
    final rule = RecurringRule(
      id: 1,
      name: '繳卡費',
      type: TransactionType.transfer,
      amount: 5000,
      accountId: 1,
      toAccountId: 2,
      note: '',
      unit: RepeatUnit.month,
      interval: 1,
      day: 2,
      startDate: '2026-12-01',
      paidBefore: 0,
      confirmFirst: false,
      isPaused: false,
      createdAt: DateTime(2026),
    );
    expect(suggestRecurring(list, [rule], today), isEmpty);
  });

  test('超過 12 個月以前的紀錄不看', () {
    final old = [
      for (var m = 1; m <= 11; m++)
        entry('2024-${m.toString().padLeft(2, '0')}-05', 100, note: '很久以前'),
    ];
    expect(suggestRecurring(old, const [], today), isEmpty);
  });
}
