import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/stats/stats_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// 不用資料庫，直接組出假的紀錄。純函式的測試只需要資料本身。
final _account = Account(
  id: 1,
  name: '現金',
  type: AccountType.cash,
  initialBalance: 0,
  sortOrder: 0,
  isArchived: false,
  createdAt: DateTime(2026),
  currency: 'TWD',
  exchangeRate: 1,
  includeInTotal: true,
);

Category _category(
  int id,
  String name, {
  int sortOrder = 0,
  CategoryType type = CategoryType.expense,
}) => Category(
  id: id,
  name: name,
  type: type,
  icon: 'more_horiz',
  color: 0xFF757575,
  sortOrder: sortOrder,
  isDefault: false,
  isHidden: false,
);

var _nextId = 1;
TransactionDetails _entry(
  TransactionType type,
  int amount,
  String date, {
  Category? category,
  Subcategory? subcategory,
}) {
  final now = DateTime(2026);
  return TransactionDetails(
    entry: TransactionEntry(
      id: _nextId++,
      type: type,
      amount: amount,
      accountId: 1,
      toAccountId: type == TransactionType.transfer ? 2 : null,
      categoryId: category?.id,
      subcategoryId: subcategory?.id,
      occurredOn: date,
      note: '',
      createdAt: now,
      updatedAt: now,
    ),
    account: _account,
    toAccount: type == TransactionType.transfer ? _account : null,
    category: category,
    subcategory: subcategory,
  );
}

Subcategory _sub(int id, int categoryId, String name, {int sortOrder = 0}) =>
    Subcategory(
      id: id,
      categoryId: categoryId,
      name: name,
      sortOrder: sortOrder,
      isHidden: false,
    );

void main() {
  final food = _category(1, '飲食', sortOrder: 0);
  final clothes = _category(2, '交通', sortOrder: 1);
  final fun = _category(3, '電信', sortOrder: 2);
  final salary = _category(8, '主動收入', type: CategoryType.income);

  group('分類統計', () {
    test('依分類加總，由大到小，佔比加起來是 1', () {
      final slices = categoryBreakdown([
        _entry(TransactionType.expense, 100, '2026-12-01', category: food),
        _entry(TransactionType.expense, 300, '2026-12-02', category: clothes),
        _entry(TransactionType.expense, 50, '2026-12-03', category: food),
        _entry(TransactionType.expense, 50, '2026-12-03', category: fun),
      ], TransactionType.expense);

      expect([for (final s in slices) s.category.name], ['交通', '飲食', '電信']);
      expect([for (final s in slices) s.amount], [300, 150, 50]);
      expect(slices[0].ratio, 0.6);
      expect(slices.fold(0.0, (sum, s) => sum + s.ratio), closeTo(1, 1e-9));
    });

    test('只算指定的類型；轉帳不算', () {
      final entries = [
        _entry(TransactionType.expense, 100, '2026-12-01', category: food),
        _entry(TransactionType.income, 50000, '2026-12-01', category: salary),
        _entry(TransactionType.transfer, 999, '2026-12-01'),
      ];
      expect(
        categoryBreakdown(entries, TransactionType.expense).single.amount,
        100,
      );
      expect(
        categoryBreakdown(entries, TransactionType.income).single.amount,
        50000,
      );
    });

    test('金額相同時，依分類管理裡的順序', () {
      final slices = categoryBreakdown([
        _entry(TransactionType.expense, 100, '2026-12-01', category: fun),
        _entry(TransactionType.expense, 100, '2026-12-01', category: food),
      ], TransactionType.expense);
      expect([for (final s in slices) s.category.name], ['飲食', '電信']);
    });

    test('沒有紀錄時是空的', () {
      expect(categoryBreakdown([], TransactionType.expense), isEmpty);
    });
  });

  group('每日合計', () {
    test('長度等於當月天數，金額放在正確的日子', () {
      final daily = dailyTotals(
        [
          _entry(TransactionType.expense, 100, '2026-12-01', category: food),
          _entry(TransactionType.expense, 20, '2026-12-01', category: fun),
          _entry(TransactionType.expense, 300, '2026-12-31', category: food),
          _entry(TransactionType.income, 50000, '2026-12-05', category: salary),
        ],
        TransactionType.expense,
        DateTime(2026, 12),
      );

      expect(daily.length, 31);
      expect(daily.first, 120);
      expect(daily.last, 300);
      expect(daily[4], 0); // 12/5 的收入不算在支出裡
    });

    test('2 月只有 28 天', () {
      expect(
        dailyTotals([], TransactionType.expense, DateTime(2026, 2)).length,
        28,
      );
    });
  });

  group('日平均', () {
    final today = DateTime(2026, 12, 2);

    test('本月只除到今天：12/2 就除以 2', () {
      expect(elapsedDays(DateTime(2026, 12), today), 2);
      final daily = List.filled(31, 0)
        ..[0] = 100
        ..[1] = 300;
      expect(dailyAverage(daily, DateTime(2026, 12), today), 200);
    });

    test('本月今天之後預先記的帳，不算進日平均', () {
      final daily = List.filled(31, 0)
        ..[0] = 100
        ..[24] = 30000; // 12/25 先記房租
      expect(dailyAverage(daily, DateTime(2026, 12), today), 50);
    });

    test('過去的月份除以整個月', () {
      expect(elapsedDays(DateTime(2026, 11), today), 30);
      final daily = List.filled(30, 0)..[0] = 3000;
      expect(dailyAverage(daily, DateTime(2026, 11), today), 100);
    });

    test('跨年：去年 12 月也是過去的月份', () {
      expect(elapsedDays(DateTime(2025, 12), DateTime(2026, 1, 15)), 31);
    });

    test('未來的月份沒有日平均', () {
      expect(elapsedDays(DateTime(2027, 1), today), 0);
      expect(dailyAverage(List.filled(31, 0), DateTime(2027, 1), today), 0);
    });

    test('四捨五入到整數元', () {
      final daily = List.filled(30, 0)..[0] = 100; // 100 / 30 = 3.33
      expect(dailyAverage(daily, DateTime(2026, 11), today), 3);
    });
  });

  group('subcategoryBreakdown：分類底下的子分類明細', () {
    final food = _category(1, '飲食');
    final transport = _category(2, '交通');
    final lunch = _sub(1, 1, '午餐', sortOrder: 0);
    final dinner = _sub(2, 1, '晚餐', sortOrder: 1);
    final drink = _sub(3, 1, '飲料', sortOrder: 2);

    test('依金額由大到小，「未指定」放最後；只算這個分類、這個類型', () {
      final slices = subcategoryBreakdown(
        [
          _entry(
            TransactionType.expense,
            100,
            '2026-12-01',
            category: food,
            subcategory: lunch,
          ),
          _entry(
            TransactionType.expense,
            300,
            '2026-12-01',
            category: food,
            subcategory: dinner,
          ),
          _entry(TransactionType.expense, 500, '2026-12-02', category: food),
          _entry(
            TransactionType.expense,
            100,
            '2026-12-03',
            category: food,
            subcategory: lunch,
          ),
          _entry(
            TransactionType.expense,
            999,
            '2026-12-03',
            category: transport,
          ),
        ],
        TransactionType.expense,
        food.id,
      );
      expect([for (final s in slices) s.subcategory?.name], ['晚餐', '午餐', null]);
      expect([for (final s in slices) s.amount], [300, 200, 500]);
      expect(slices.first.ratio, 0.3);
    });

    test('金額相同時依子分類的排序', () {
      final slices = subcategoryBreakdown(
        [
          _entry(
            TransactionType.expense,
            50,
            '2026-12-01',
            category: food,
            subcategory: drink,
          ),
          _entry(
            TransactionType.expense,
            50,
            '2026-12-01',
            category: food,
            subcategory: lunch,
          ),
        ],
        TransactionType.expense,
        food.id,
      );
      expect([for (final s in slices) s.subcategory!.name], ['午餐', '飲料']);
    });

    test('完全沒有用到子分類時回傳空清單', () {
      expect(
        subcategoryBreakdown(
          [_entry(TransactionType.expense, 100, '2026-12-01', category: food)],
          TransactionType.expense,
          food.id,
        ),
        isEmpty,
      );
    });
  });
}
