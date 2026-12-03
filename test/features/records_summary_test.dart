import 'package:centsible/data/database.dart';
import 'package:centsible/features/records/records_summary.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> categoryId(String name, CategoryType type) async {
    final list = await db.categoriesDao.watchByType(type).first;
    return list.firstWhere((c) => c.name == name).id;
  }

  test('Totals：轉帳不算收入也不算支出', () async {
    final food = await categoryId('飲食', CategoryType.expense);
    final salary = await categoryId('主動收入', CategoryType.income);
    final day = DateTime(2026, 12, 2);
    final dao = db.transactionsDao;
    await dao.addIncome(
      amount: 50000,
      accountId: 2,
      categoryId: salary,
      date: day,
    );
    await dao.addExpense(
      amount: 120,
      accountId: 1,
      categoryId: food,
      date: day,
    );
    await dao.addExpense(amount: 80, accountId: 1, categoryId: food, date: day);
    await dao.addTransfer(
      amount: 3000,
      fromAccountId: 2,
      toAccountId: 1,
      date: day,
    );

    final totals = Totals.of(await dao.watchMonthDetails(2026, 12).first);
    expect(totals.income, 50000);
    expect(totals.expense, 200);
    expect(totals.net, 49800);
  });

  test('groupByDay：依日期分組、保持順序，並算出每日小計', () async {
    final food = await categoryId('飲食', CategoryType.expense);
    final dao = db.transactionsDao;
    await dao.addExpense(
      amount: 100,
      accountId: 1,
      categoryId: food,
      date: DateTime(2026, 12, 1),
    );
    await dao.addExpense(
      amount: 200,
      accountId: 1,
      categoryId: food,
      date: DateTime(2026, 12, 3),
    );
    await dao.addExpense(
      amount: 300,
      accountId: 1,
      categoryId: food,
      date: DateTime(2026, 12, 3),
    );

    final groups = groupByDay(await dao.watchMonthDetails(2026, 12).first);
    expect(groups.map((g) => g.dateKey), ['2026-12-03', '2026-12-01']);
    expect(groups[0].items, hasLength(2));
    expect(groups[0].totals.expense, 500);
    expect(groups[1].totals.expense, 100);
  });

  test('groupByDay：沒有紀錄時回傳空清單', () {
    expect(groupByDay([]), isEmpty);
  });
}
