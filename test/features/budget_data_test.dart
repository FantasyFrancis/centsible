// 階段 18：預算的計算。
import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/budget/budget_data.dart';
import 'package:flutter_test/flutter_test.dart';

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

Category _category(int id, String name, int sortOrder) => Category(
  id: id,
  name: name,
  type: CategoryType.expense,
  icon: 'more_horiz',
  color: 0xFF757575,
  sortOrder: sortOrder,
  isDefault: false,
  isHidden: false,
);

var _nextId = 1;
TransactionDetails _entry(TransactionType type, int amount, Category? c) {
  final now = DateTime(2026);
  return TransactionDetails(
    entry: TransactionEntry(
      id: _nextId++,
      type: type,
      amount: amount,
      accountId: 1,
      toAccountId: type == TransactionType.transfer ? 2 : null,
      categoryId: c?.id,
      occurredOn: '2026-12-10',
      note: '',
      createdAt: now,
      updatedAt: now,
    ),
    account: _account,
    toAccount: type == TransactionType.transfer ? _account : null,
    category: c,
  );
}

void main() {
  final food = _category(1, '飲食', 0);
  final fun = _category(2, '娛樂', 1);
  final car = _category(3, '交通', 2);

  test('總預算：已花只算支出，還能花扣掉還沒到期的固定支出', () {
    final lines = budgetLines(
      budgets: [
        Budget(id: 1, categoryId: null, amount: 20000),
        Budget(id: 2, categoryId: 2, amount: 3000),
        Budget(id: 3, categoryId: 1, amount: 8000),
      ],
      entries: [
        _entry(TransactionType.expense, 5000, food),
        _entry(TransactionType.expense, 3500, fun),
        _entry(TransactionType.expense, 1000, car),
        _entry(TransactionType.income, 50000, null),
        _entry(TransactionType.transfer, 9999, null),
      ],
      categories: [food, fun, car],
      upcoming: {1: 1200, 3: 800},
    );
    final total = lines.total!;
    expect(total.spent, 9500);
    expect(total.upcoming, 2000);
    expect(total.left, 8500);
    // 分類依分類排序：飲食、娛樂
    expect([for (final l in lines.categories) l.category!.name], ['飲食', '娛樂']);
    expect(lines.categories[0].left, 8000 - 5000 - 1200);
    expect(lines.categories[1].left, -500);
  });

  test('只有分類預算時，總預算是 null', () {
    final lines = budgetLines(
      budgets: [Budget(id: 1, categoryId: 1, amount: 100)],
      entries: const [],
      categories: [food],
      upcoming: const {},
    );
    expect(lines.total, isNull);
    expect(lines.categories.single.left, 100);
  });

  test('月份過了多少', () {
    final today = DateTime(2026, 12, 16);
    expect(monthElapsed(DateTime(2026, 11), today), 1);
    expect(monthElapsed(DateTime(2027, 1), today), 0);
    expect(monthElapsed(DateTime(2026, 12), today), closeTo(16 / 31, 1e-9));
  });

  test('花得比日子快：多 10% 以上才提醒；超支時不提醒（已經顯示超支）', () {
    BudgetLine line(int spent) =>
        BudgetLine(category: null, budget: 1000, spent: spent, upcoming: 0);
    expect(spendingTooFast(line(550), 0.5), isFalse);
    expect(spendingTooFast(line(650), 0.5), isTrue);
    expect(spendingTooFast(line(1200), 0.5), isFalse);
  });
}
