/// 固定收支「還剩幾期、還要繳多少」的計算：純函式，不碰資料庫。
library;

import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../database.dart';
import 'schedule.dart';

/// 有結束日期（或共幾期）的固定收支，目前進行到哪裡。
class RecurringProgress {
  const RecurringProgress({
    required this.total,
    required this.remaining,
    required this.last,
  });

  /// 總共幾期（含開始日期以前、在 App 以外已繳的）。
  final int total;

  /// 還剩幾次：下次日期到最後一次（含到期還沒確認的）。
  final int remaining;

  /// 最後一次的日期；整段期間一次都沒有時是 null。
  final DateTime? last;

  /// 已經過了幾期（記入、略過、App 以外已繳的都算）。
  int get done => total - remaining;
}

/// [rule] 的進度；不結束的回傳 null。
RecurringProgress? recurringProgress(RecurringRule rule) {
  if (rule.endDate == null) return null;
  final schedule = Schedule.of(rule);
  final end = schedule.end!;
  final all = occurrencesBetween(schedule, schedule.start, end);
  final remaining = rule.nextDue == null
      ? 0
      : occurrencesBetween(schedule, parseDateKey(rule.nextDue!), end).length;
  return RecurringProgress(
    total: rule.paidBefore + all.length,
    remaining: remaining,
    last: all.isEmpty ? null : all.last,
  );
}

/// 這一項是不是「錢流出去」：支出，以及轉帳（車貸、卡費常常是轉到負債帳戶）。
bool isOutflow(RecurringRule rule) => rule.type != TransactionType.income;

/// 這一項目前在使用中：沒有暫停、還沒結束。
bool isActive(RecurringRule rule) => !rule.isPaused && rule.nextDue != null;

/// 固定收支頁上方的總計，金額都是台幣。
class RecurringTotals {
  const RecurringTotals({
    this.toPay = 0,
    this.toReceive = 0,
    this.monthlyOut = 0,
    this.variableCount = 0,
  });

  /// 有結束日期的支出和轉帳，剩下的期數總共還要付多少。
  final int toPay;

  /// 有結束日期的收入，剩下的期數總共還會收到多少。
  final int toReceive;

  /// 使用中的支出和轉帳，平均每個月大約多少（不管有沒有結束日期）。
  final int monthlyOut;

  /// 使用中、「到期先確認金額」的支出和轉帳有幾項：金額不固定，沒有算進上面。
  final int variableCount;
}

/// 平均一個月有幾次。每週的一年 52 次，所以一個月 52÷12 次。
double timesPerMonth(RepeatUnit unit, int interval) => switch (unit) {
  RepeatUnit.month => 1 / interval,
  RepeatUnit.week => 52 / 12 / interval,
  RepeatUnit.year => 1 / 12 / interval,
};

/// 算出 [rules] 的總計。[accounts] 用來把外幣換成台幣（找不到的帳戶當台幣）。
RecurringTotals recurringTotals(
  List<RecurringRule> rules,
  Map<int, Account> accounts,
) {
  var toPay = 0;
  var toReceive = 0;
  var monthly = 0.0;
  var variable = 0;
  for (final rule in rules) {
    if (!isActive(rule)) continue;
    if (rule.confirmFirst) {
      if (isOutflow(rule)) variable++;
      continue;
    }
    final twd = _twd(rule, accounts);
    final progress = recurringProgress(rule);
    if (progress != null) {
      if (isOutflow(rule)) {
        toPay += twd * progress.remaining;
      } else {
        toReceive += twd * progress.remaining;
      }
    }
    if (isOutflow(rule)) {
      monthly += twd * timesPerMonth(rule.unit, rule.interval);
    }
  }
  return RecurringTotals(
    toPay: toPay,
    toReceive: toReceive,
    monthlyOut: monthly.round(),
    variableCount: variable,
  );
}

/// [month] 這個月，[today] 之後（不含今天）還會自動記入的支出：分類 id → 台幣金額。
///
/// 今天和以前到期的，打開 App 時已經自動記入了，算在「已花」裡。
/// 暫停的、到期先確認金額的、轉帳和收入不算。過去的月份回傳空的。
Map<int?, int> upcomingExpenses(
  List<RecurringRule> rules,
  Map<int, Account> accounts,
  DateTime month,
  DateTime today,
) {
  final monthStart = DateTime(month.year, month.month);
  final monthEnd = DateTime(month.year, month.month + 1, 0);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final result = <int?, int>{};
  if (monthEnd.isBefore(tomorrow)) return result;
  for (final rule in rules) {
    if (!isActive(rule) || rule.confirmFirst) continue;
    if (rule.type != TransactionType.expense) continue;
    var from = parseDateKey(rule.nextDue!);
    if (from.isBefore(monthStart)) from = monthStart;
    if (from.isBefore(tomorrow)) from = tomorrow;
    final times = occurrencesBetween(Schedule.of(rule), from, monthEnd).length;
    if (times == 0) continue;
    result[rule.categoryId] =
        (result[rule.categoryId] ?? 0) + _twd(rule, accounts) * times;
  }
  return result;
}

int _twd(RecurringRule rule, Map<int, Account> accounts) {
  final account = accounts[rule.accountId];
  return account == null ? rule.amount : account.twdValue(rule.amount);
}

/// 固定收支頁的分組（階段 18 改版）。
enum RecurringGroup {
  /// 有結束日期或期數的支出、轉帳：車貸、手機分期。
  installment('分期・有期限'),

  /// 不結束的支出：房租、訂閱。
  expense('每月固定支出'),

  /// 不結束的轉帳：繳卡費、存錢。
  transfer('轉帳'),

  /// 收入（有沒有結束日期都在這裡）。
  income('收入'),

  /// 暫停中、已結束的，放最後。
  inactive('暫停・已結束');

  const RecurringGroup(this.label);
  final String label;
}

RecurringGroup groupOf(RecurringRule rule) {
  if (!isActive(rule)) return RecurringGroup.inactive;
  if (rule.type == TransactionType.income) return RecurringGroup.income;
  if (rule.endDate != null) return RecurringGroup.installment;
  return rule.type == TransactionType.transfer
      ? RecurringGroup.transfer
      : RecurringGroup.expense;
}

/// 一組的小計（台幣）：分期是「還要繳」，其他是「平均每月」。
/// 金額不固定（到期先確認）的不算，另外數有幾項。暫停・已結束的沒有小計。
({int amount, int variable}) groupSubtotal(
  RecurringGroup group,
  List<RecurringRule> rules,
  Map<int, Account> accounts,
) {
  var amount = 0.0;
  var variable = 0;
  for (final rule in rules) {
    if (rule.confirmFirst) {
      variable++;
      continue;
    }
    final twd = _twd(rule, accounts);
    if (group == RecurringGroup.installment) {
      amount += twd * (recurringProgress(rule)?.remaining ?? 0);
    } else {
      amount += twd * timesPerMonth(rule.unit, rule.interval);
    }
  }
  return (amount: amount.round(), variable: variable);
}
