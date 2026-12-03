import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/stats/stats_period.dart';
import 'package:centsible/features/stats/trend_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 2);

  Account account(
    int id, {
    int initial = 0,
    String currency = 'TWD',
    double rate = 1,
    bool include = true,
  }) => Account(
    id: id,
    name: '帳戶$id',
    type: AccountType.cash,
    initialBalance: initial,
    sortOrder: id,
    isArchived: false,
    createdAt: DateTime(2026),
    groupId: null,
    currency: currency,
    exchangeRate: rate,
    includeInTotal: include,
  );

  Category category(int id, {String name = '飲食', int sortOrder = 0}) =>
      Category(
        id: id,
        name: name,
        type: CategoryType.expense,
        icon: 'restaurant',
        color: 0xFF000000,
        sortOrder: sortOrder,
        isDefault: false,
        isHidden: false,
      );

  final cash = account(1);
  final food = category(1);
  final fun = category(2, name: '娛樂', sortOrder: 1);
  var nextId = 1;

  TransactionDetails entry(
    String date,
    int amount, {
    TransactionType type = TransactionType.expense,
    Account? from,
    Account? to,
    int? toAmount,
    Category? cat,
    int? sub,
  }) {
    final a = from ?? cash;
    final c = type == TransactionType.transfer ? null : (cat ?? food);
    return TransactionDetails(
      entry: TransactionEntry(
        id: nextId++,
        type: type,
        amount: amount,
        accountId: a.id,
        toAccountId: to?.id,
        toAmount: toAmount,
        categoryId: c?.id,
        subcategoryId: sub,
        occurredOn: date,
        note: '',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      account: a,
      toAccount: to,
      category: c,
    );
  }

  group('期間', () {
    test('近 12 個月：包含這個月', () {
      final p = StatsPeriod.last12(today);
      expect(p.startKey, '2026-01-01');
      expect(p.endKey, '2026-12-31');
      expect(p.buckets, hasLength(12));
      expect(p.rangeText, '2026年1月 – 12月');
    });

    test('跨年的近 12 個月', () {
      final p = StatsPeriod.last12(DateTime(2027, 3, 10));
      expect(p.rangeText, '2026年4月 – 2027年3月');
      expect(p.buckets.first.axisLabel(first: true), '4月\n2026');
      expect(p.buckets[9].axisLabel(first: false), '1月\n2027');
      expect(p.buckets[1].axisLabel(first: false), '5月');
    });

    test('自訂到某一天：頭尾不滿一個月', () {
      final p = StatsPeriod.custom(
        DateTime(2026, 6, 10),
        DateTime(2026, 3, 15),
      );
      expect(p.rangeText, '2026年3月15日 – 6月10日');
      final b = p.buckets;
      expect(
        [for (final x in b) x.label],
        ['2026/3/15–3/31', '2026年4月', '2026年5月', '2026/6/1–6/10'],
      );
      expect([for (final x in b) x.partial], [true, false, false, true]);
      expect(p.containsKey('2026-03-14'), isFalse);
      expect(p.containsKey('2026-03-15'), isTrue);
      expect(p.containsKey('2026-06-10'), isTrue);
      expect(p.containsKey('2026-06-11'), isFalse);
    });

    test('同一個月裡的幾天', () {
      final p = StatsPeriod.custom(DateTime(2026, 2, 3), DateTime(2026, 2, 9));
      expect(p.buckets.single.label, '2026/2/3–2/9');
    });

    test('某一年、全部', () {
      expect(StatsPeriod.year(2025).rangeText, '2025年');
      expect(StatsPeriod.year(2025).buckets, hasLength(12));
      final all = StatsPeriod.all(DateTime(2025, 10, 21), today);
      expect(all.rangeText, '2025年10月 – 2026年12月');
      expect(all.buckets, hasLength(15));
    });
  });

  group('收支', () {
    test('每月合計；轉帳不算；期間外不算；外幣換成台幣', () {
      final yen = account(2, currency: 'JPY', rate: 0.2);
      final p = StatsPeriod.custom(
        DateTime(2026, 3, 15),
        DateTime(2026, 5, 31),
      );
      final totals = bucketTotals([
        entry('2026-03-14', 999), // 期間外
        entry('2026-03-15', 100),
        entry('2026-03-20', 5000, type: TransactionType.income),
        entry('2026-04-01', 300, type: TransactionType.transfer, to: yen),
        entry('2026-04-02', 100000, from: yen), // ¥1,000 → $200
        entry('2026-06-01', 999), // 期間外
      ], p.buckets);
      expect([for (final t in totals) t.expense], [100, 200, 0]);
      expect([for (final t in totals) t.income], [5000, 0, 0]);
      final sum = sumTotals(totals);
      expect(sum.net, 4700);
      expect(sum.savingsRate, closeTo(0.94, 0.0001));
      expect(const PeriodTotals(expense: 10).savingsRate, isNull);
    });

    test('平均不含還沒過完的月份', () {
      final buckets = StatsPeriod.last12(today).buckets;
      final idx = averageIndices(buckets, today);
      expect(idx, hasLength(11)); // 12 月還沒過完
      final onlyThisMonth = StatsPeriod.custom(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 31),
      ).buckets;
      expect(averageIndices(onlyThisMonth, today), [0]);
      expect(averageOf([10, 20, 31], [0, 2]), 21);
      expect(averageOf([10], []), 0);
    });

    test('單一分類、子分類每月合計', () {
      final p = StatsPeriod.custom(DateTime(2026, 1, 1), DateTime(2026, 2, 28));
      final list = [
        entry('2026-01-05', 100, sub: 7),
        entry('2026-01-06', 50),
        entry('2026-02-05', 30, cat: fun),
      ];
      expect(
        categoryBucketTotals(list, p.buckets, TransactionType.expense, 1),
        [150, 0],
      );
      expect(
        categoryBucketTotals(
          list,
          p.buckets,
          TransactionType.expense,
          1,
          subcategoryId: 7,
        ),
        [100, 0],
      );
    });
  });

  group('分類比較', () {
    final list = [
      entry('2026-08-10', 300), // 飲食：前 3 個月 300、600、900
      entry('2026-09-10', 600),
      entry('2026-10-10', 900),
      entry('2026-11-10', 1200), // 這個月
      entry('2026-11-11', 500, cat: fun), // 娛樂：新出現
      entry('2026-07-10', 99999), // 太早，不算
    ];

    test('跟上個月比', () {
      final c = categoryChanges(
        list,
        TransactionType.expense,
        DateTime(2026, 11),
        CompareBase.lastMonth,
      );
      expect([for (final x in c) x.category.name], ['娛樂', '飲食']);
      expect(c[0].ratio, isNull);
      expect(c[1].base, 900);
      expect(c[1].diff, 300);
      expect(c[1].ratio, closeTo(1 / 3, 0.0001));
    });

    test('跟前 3 個月平均比', () {
      final c = categoryChanges(
        list,
        TransactionType.expense,
        DateTime(2026, 11),
        CompareBase.last3Average,
      );
      final foodChange = c.firstWhere((x) => x.category.id == 1);
      expect(foodChange.base, 600); // (300 + 600 + 900) / 3
      expect(foodChange.diff, 600);
      expect(c.first.category.id, 1); // 增加最多的排第一
    });

    test('這個月沒有、上個月有：減少 100%', () {
      final c = categoryChanges(
        list,
        TransactionType.expense,
        DateTime(2026, 12),
        CompareBase.lastMonth,
      );
      final foodChange = c.firstWhere((x) => x.category.id == 1);
      expect(foodChange.current, 0);
      expect(foodChange.ratio, -1);
    });
  });

  group('淨資產走勢', () {
    test('期初餘額、收支、轉帳、外幣、不計入的帳戶、資產負債分開', () {
      final bank = account(2, initial: 10000);
      final card = account(3);
      final yen = account(4, currency: 'JPY', rate: 0.2, initial: 100000);
      final friend = account(5, initial: 5000, include: false);
      final accounts = [cash, bank, card, yen, friend];
      final list = [
        entry('2026-10-05', 30000, type: TransactionType.income, from: bank),
        entry('2026-10-20', 2000, from: card), // 信用卡負債
        entry(
          '2026-11-02',
          2000,
          type: TransactionType.transfer,
          from: bank,
          to: card,
        ),
        entry(
          '2026-11-03',
          1000,
          type: TransactionType.transfer,
          from: bank,
          to: yen,
          toAmount: 500000,
        ),
        entry('2026-12-01', 500, from: cash),
        entry('2026-12-25', 99999, from: bank), // 今天之後，不算
      ];
      final p = StatsPeriod.custom(DateTime(2026, 9, 1), DateTime(2027, 1, 31));
      final points = netWorthSeries(accounts, list, p.buckets, today);
      // 9 月底：銀行 10,000 + 日圓 ¥1,000（$200）
      expect(points[0]!.assets, 10200);
      expect(points[0]!.liabilities, 0);
      // 10 月底：銀行 40,000、日圓 $200；卡 -2,000
      expect(points[1]!.assets, 40200);
      expect(points[1]!.liabilities, -2000);
      expect(points[1]!.net, 38200);
      // 11 月底：銀行 37,000、日圓 ¥6,000（$1,200）、卡 0
      expect(points[2]!.assets, 38200);
      expect(points[2]!.liabilities, 0);
      // 12 月：算到今天（12/2）；現金 -500
      expect(points[3]!.date, today);
      expect(points[3]!.liabilities, -500);
      expect(points[3]!.net, 37700);
      // 明年 1 月還沒開始
      expect(points[4], isNull);
    });
  });
}
