// 階段 18：固定收支還剩幾期、還要繳多少。
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/progress.dart';
import 'package:flutter_test/flutter_test.dart';

Account _account(int id, {String currency = 'TWD', double rate = 1}) => Account(
  id: id,
  name: '帳戶$id',
  type: AccountType.bank,
  initialBalance: 0,
  sortOrder: 0,
  isArchived: false,
  createdAt: DateTime(2026),
  currency: currency,
  exchangeRate: rate,
  includeInTotal: true,
);

var _id = 1;
RecurringRule _rule({
  TransactionType type = TransactionType.expense,
  int amount = 1000,
  int accountId = 1,
  int? categoryId = 10,
  RepeatUnit unit = RepeatUnit.month,
  int interval = 1,
  int day = 5,
  String start = '2026-01-01',
  String? end,
  String? nextDue = '2026-12-05',
  int? totalCount,
  int paidBefore = 0,
  bool confirmFirst = false,
  bool isPaused = false,
}) => RecurringRule(
  id: _id++,
  name: '項目',
  type: type,
  amount: amount,
  accountId: accountId,
  toAccountId: type == TransactionType.transfer ? 2 : null,
  categoryId: type == TransactionType.transfer ? null : categoryId,
  note: '',
  unit: unit,
  interval: interval,
  day: day,
  startDate: start,
  endDate: end,
  nextDue: nextDue,
  totalCount: totalCount,
  paidBefore: paidBefore,
  confirmFirst: confirmFirst,
  isPaused: isPaused,
  createdAt: DateTime(2026),
);

void main() {
  final accounts = {
    1: _account(1),
    2: _account(2),
    3: _account(3, currency: 'USD', rate: 32),
  };

  group('進度', () {
    test('不結束的沒有進度', () {
      expect(recurringProgress(_rule()), isNull);
    });

    test('車貸共 60 期、已繳 24 期、App 裡已經過了 11 期', () {
      // 2026-01-05 起 36 期，最後一期 2028-12-05；下次 2026-12-05 是第 12 次。
      final p = recurringProgress(
        _rule(totalCount: 60, paidBefore: 24, end: '2028-12-05'),
      )!;
      expect(p.total, 60);
      expect(p.remaining, 25);
      expect(p.done, 35);
      expect(p.last, DateTime(2028, 12, 5));
    });

    test('到某一天：結束日期不是剛好那一次時，最後一次是之前最近的那次', () {
      final p = recurringProgress(_rule(end: '2027-03-01'))!;
      expect(p.remaining, 3); // 12/5、1/5、2/5
      expect(p.last, DateTime(2027, 2, 5));
    });

    test('已結束：還剩 0', () {
      final p = recurringProgress(_rule(end: '2026-06-30', nextDue: null))!;
      expect(p.remaining, 0);
      expect(p.done, 6);
    });
  });

  group('總計', () {
    test('有期限的支出和轉帳算「還要繳」，收入算「還會收到」', () {
      final t = recurringTotals([
        _rule(amount: 1000, end: '2027-02-28'), // 3 次
        _rule(
          type: TransactionType.transfer,
          amount: 500,
          end: '2027-01-31',
        ), // 2 次
        _rule(
          type: TransactionType.income,
          amount: 300,
          end: '2027-01-31',
        ), // 2 次
      ], accounts);
      expect(t.toPay, 3000 + 1000);
      expect(t.toReceive, 600);
      expect(t.monthlyOut, 1500);
    });

    test('外幣照帳戶匯率換成台幣', () {
      // 美金帳戶，金額存的是美分：10 美元 × 32 = 320 元，共 2 次
      final t = recurringTotals([
        _rule(accountId: 3, amount: 1000, end: '2027-01-31'),
      ], accounts);
      expect(t.toPay, 640);
    });

    test('金額不固定的不算，只數有幾項；暫停、已結束的不算', () {
      final t = recurringTotals([
        _rule(confirmFirst: true, end: '2027-12-31'),
        _rule(confirmFirst: true),
        _rule(type: TransactionType.income, confirmFirst: true),
        _rule(isPaused: true, end: '2027-12-31'),
        _rule(end: '2026-06-30', nextDue: null),
      ], accounts);
      expect(t.toPay, 0);
      expect(t.monthlyOut, 0);
      expect(t.variableCount, 2);
    });

    test('每月約多少：每週的乘 52÷12，每年的除以 12，每 2 個月的除以 2', () {
      final t = recurringTotals([
        _rule(unit: RepeatUnit.week, day: 1, amount: 120),
        _rule(unit: RepeatUnit.year, amount: 12000),
        _rule(interval: 2, amount: 600),
      ], accounts);
      expect(t.monthlyOut, 520 + 1000 + 300);
    });
  });

  group('這個月還沒到期的固定支出', () {
    final today = DateTime(2026, 12, 16);

    test('今天以後才算；依分類加總；收入、轉帳、暫停、先確認的不算', () {
      final upcoming = upcomingExpenses(
        [
          _rule(day: 20, nextDue: '2026-12-20', amount: 300),
          _rule(day: 25, nextDue: '2026-12-25', amount: 200, categoryId: 11),
          _rule(day: 16, nextDue: '2027-01-16', amount: 999), // 今天已經記了
          _rule(
            unit: RepeatUnit.week,
            day: 1,
            nextDue: '2026-12-21',
            amount: 50,
          ),
          _rule(type: TransactionType.income, day: 28, nextDue: '2026-12-28'),
          _rule(type: TransactionType.transfer, day: 28, nextDue: '2026-12-28'),
          _rule(isPaused: true, day: 28, nextDue: '2026-12-28'),
          _rule(confirmFirst: true, day: 28, nextDue: '2026-12-28'),
        ],
        accounts,
        DateTime(2026, 12),
        today,
      );
      // 每週一：12/21、12/28
      expect(upcoming, {10: 300 + 100, 11: 200});
    });

    test('過去的月份是空的；未來的月份算整個月', () {
      final rules = [_rule(day: 5, nextDue: '2026-12-05', end: '2027-01-31')];
      expect(
        upcomingExpenses(rules, accounts, DateTime(2026, 11), today),
        isEmpty,
      );
      expect(upcomingExpenses(rules, accounts, DateTime(2027, 1), today), {
        10: 1000,
      });
      expect(
        upcomingExpenses(rules, accounts, DateTime(2027, 2), today),
        isEmpty,
      );
    });
  });

  group('分組與小計', () {
    test('有期限的支出、轉帳是分期；收入都在收入；暫停、已結束放最後', () {
      expect(groupOf(_rule(end: '2027-12-31')), RecurringGroup.installment);
      expect(
        groupOf(_rule(type: TransactionType.transfer, end: '2027-12-31')),
        RecurringGroup.installment,
      );
      expect(groupOf(_rule()), RecurringGroup.expense);
      expect(
        groupOf(_rule(type: TransactionType.transfer)),
        RecurringGroup.transfer,
      );
      expect(
        groupOf(_rule(type: TransactionType.income, end: '2027-12-31')),
        RecurringGroup.income,
      );
      expect(groupOf(_rule(isPaused: true)), RecurringGroup.inactive);
      expect(groupOf(_rule(nextDue: null)), RecurringGroup.inactive);
    });

    test('分期的小計是還要繳，其他是每月；金額不固定的另計', () {
      expect(
        groupSubtotal(RecurringGroup.installment, [
          _rule(amount: 1000, end: '2027-02-28'),
          _rule(confirmFirst: true, end: '2027-02-28'),
        ], accounts),
        (amount: 3000, variable: 1),
      );
      expect(
        groupSubtotal(RecurringGroup.expense, [
          _rule(amount: 390),
          _rule(amount: 12000, unit: RepeatUnit.year),
        ], accounts),
        (amount: 1390, variable: 0),
      );
    });
  });
}
