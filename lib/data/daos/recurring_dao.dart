import 'package:drift/drift.dart';

import '../../core/local_date.dart';
import '../database.dart';
import '../recurring/schedule.dart';

part 'recurring_dao.g.dart';

/// 一次「到期、等使用者確認」的固定收支。
class PendingOccurrence {
  const PendingOccurrence(this.rule, this.date);

  final RecurringRule rule;
  final DateTime date;
}

/// 自動記入的結果。
class RecurringRunResult {
  const RecurringRunResult({this.created = const [], this.failed = const []});

  /// 這次自動記入的紀錄 id。
  final List<int> created;

  /// 記不進去的固定收支名稱（例如分類被改成另一種類型），會留到下次再試。
  final List<String> failed;
}

/// 固定收支的欄位（不含頻率）。新增、修改都用它，參數比較不容易漏。
class RecurringEntry {
  const RecurringEntry({
    required this.name,
    required this.type,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.toAmount,
    this.categoryId,
    this.subcategoryId,
    this.note = '',
    this.confirmFirst = false,
  });

  final String name;
  final TransactionType type;
  final int amount;
  final int accountId;
  final int? toAccountId;
  final int? toAmount;
  final int? categoryId;
  final int? subcategoryId;
  final String note;
  final bool confirmFirst;
}

/// [rules] 裡，到 [today] 為止到期、需要確認的每一次，依日期排列。
/// 暫停的、自動記入的不算。
List<PendingOccurrence> pendingOccurrences(
  List<RecurringRule> rules,
  DateTime today,
) {
  final result = <PendingOccurrence>[
    for (final rule in rules)
      if (rule.confirmFirst && !rule.isPaused && rule.nextDue != null)
        for (final date in occurrencesBetween(
          Schedule.of(rule),
          parseDateKey(rule.nextDue!),
          today,
        ))
          PendingOccurrence(rule, date),
  ];
  result.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.rule.id.compareTo(b.rule.id);
  });
  return result;
}

/// 固定收支的新增、修改、暫停、刪除，以及到期時的自動記入與確認。
///
/// 每一項固定收支記著「下次日期」（next_due）。記入或略過一次，就往後推到
/// 再下一次。所以就算使用者把自動記入的紀錄刪掉，也不會再被補回來。
@DriftAccessor(
  tables: [RecurringRules, Transactions, Accounts, Categories, Subcategories],
)
class RecurringDao extends DatabaseAccessor<AppDatabase>
    with _$RecurringDaoMixin {
  RecurringDao(super.attachedDatabase);

  /// 一次最多補記幾筆（每一項）。避免設定錯誤時（例如很久以前的開始日期、每週一次）
  /// 一口氣寫入幾千筆。
  static const maxCatchUp = 400;

  /// 所有固定收支：使用中的依下次日期，暫停、已結束的排在後面。
  Stream<List<RecurringRule>> watchAll() {
    return (select(recurringRules)..orderBy([
          (r) => OrderingTerm.asc(r.isPaused),
          (r) => OrderingTerm(
            expression: r.nextDue.isNull(),
            mode: OrderingMode.asc,
          ),
          (r) => OrderingTerm.asc(r.nextDue),
          (r) => OrderingTerm.asc(r.id),
        ]))
        .watch();
  }

  Future<List<RecurringRule>> all() => watchAll().first;

  Future<RecurringRule?> findById(int id) =>
      (select(recurringRules)..where((r) => r.id.equals(id))).getSingleOrNull();

  /// 新增。第一次是「開始日期和今天，比較晚的那天」當天或之後最近的一次；
  /// [backfill] 為 true 時從開始日期算起，開始日期在過去的話，下次打開 App 會補上。
  Future<int> createRule(
    RecurringEntry entry,
    Schedule schedule, {
    required DateTime today,
    bool backfill = false,
  }) async {
    final values = await _validated(entry, schedule);
    schedule = schedule.resolved();
    final from = backfill ? schedule.start : _later(schedule.start, today);
    final next = occurrenceOnOrAfter(schedule, from);
    return into(recurringRules).insert(
      values.copyWith(nextDue: Value(next == null ? null : toDateKey(next))),
    );
  }

  /// 修改。只影響之後的紀錄：已經記入的不變，也不會補上今天以前的。
  Future<void> updateRule(
    int id,
    RecurringEntry entry,
    Schedule schedule, {
    required DateTime today,
  }) async {
    final rule = await _require(id);
    final values = await _validated(entry, schedule);
    schedule = schedule.resolved();
    final next = occurrenceOnOrAfter(schedule, _resumeFrom(rule, today));
    await (update(recurringRules)..where((r) => r.id.equals(id))).write(
      values.copyWith(nextDue: Value(next == null ? null : toDateKey(next))),
    );
  }

  /// 暫停或恢復。恢復時，暫停期間錯過的不補，從今天開始算。
  Future<void> setPaused(int id, bool paused, {required DateTime today}) async {
    final rule = await _require(id);
    if (paused) {
      await (update(recurringRules)..where((r) => r.id.equals(id))).write(
        const RecurringRulesCompanion(isPaused: Value(true)),
      );
      return;
    }
    final next = occurrenceOnOrAfter(
      Schedule.of(rule),
      _resumeFrom(rule, today),
    );
    await (update(recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        isPaused: const Value(false),
        nextDue: Value(next == null ? null : toDateKey(next)),
      ),
    );
  }

  /// 刪除。已經記入的紀錄保留（外鍵設定 ON DELETE SET NULL）。
  Future<void> deleteRule(int id) {
    return (delete(recurringRules)..where((r) => r.id.equals(id))).go();
  }

  /// 把到 [today] 為止到期、設定為自動記入的全部記進去。打開 App 時呼叫。
  Future<RecurringRunResult> runDue(DateTime today) {
    return transaction(() async {
      final todayKey = toDateKey(today);
      final due =
          await (select(recurringRules)..where(
                (r) =>
                    r.isPaused.equals(false) &
                    r.confirmFirst.equals(false) &
                    r.nextDue.isSmallerOrEqualValue(todayKey),
              ))
              .get();
      final created = <int>[];
      final failed = <String>[];
      for (final rule in due) {
        final schedule = Schedule.of(rule);
        DateTime? date = parseDateKey(rule.nextDue!);
        DateTime? last;
        var count = 0;
        try {
          while (date != null && !date.isAfter(today) && count < maxCatchUp) {
            created.add(await _insert(rule, date, rule.amount, rule.toAmount));
            last = date;
            date = occurrenceAfter(schedule, date);
            count++;
          }
        } on ArgumentError {
          failed.add(rule.name);
        }
        if (last != null) await _advanceTo(rule.id, last, date);
      }
      return RecurringRunResult(created: created, failed: failed);
    });
  }

  /// 確認一次到期的固定收支，用 [amount]（帳戶的單位）記入。
  /// 必須依日期順序確認：[date] 要是這一項的下次日期。
  Future<int> confirm(
    int ruleId,
    DateTime date, {
    required int amount,
    int? toAmount,
  }) {
    return transaction(() async {
      final rule = await _requireDue(ruleId, date);
      final id = await _insert(rule, date, amount, toAmount ?? rule.toAmount);
      await _advanceTo(ruleId, date, occurrenceAfter(Schedule.of(rule), date));
      return id;
    });
  }

  /// 略過一次到期的固定收支：不記入，直接推到下一次。
  Future<void> skip(int ruleId, DateTime date) {
    return transaction(() async {
      final rule = await _requireDue(ruleId, date);
      await _advanceTo(ruleId, date, occurrenceAfter(Schedule.of(rule), date));
    });
  }

  /// 是否有固定收支用到這個帳戶（轉出或轉入）。
  Future<bool> usesAccount(int id) => _exists(
    recurringRules.accountId.equals(id) | recurringRules.toAccountId.equals(id),
  );

  Future<bool> usesCategory(int id) =>
      _exists(recurringRules.categoryId.equals(id));

  Future<bool> usesSubcategory(int id) =>
      _exists(recurringRules.subcategoryId.equals(id));

  Future<bool> _exists(Expression<bool> condition) async {
    final row =
        await (selectOnly(recurringRules)
              ..addColumns([recurringRules.id])
              ..where(condition)
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<int> _insert(
    RecurringRule rule,
    DateTime date,
    int amount,
    int? toAmount,
  ) async {
    final row = await attachedDatabase.transactionsDao.validatedRow(
      type: rule.type,
      amount: amount,
      accountId: rule.accountId,
      toAccountId: rule.toAccountId,
      toAmount: toAmount,
      categoryId: rule.categoryId,
      subcategoryId: rule.subcategoryId,
      date: date,
      note: rule.note,
    );
    return into(transactions).insert(row.copyWith(recurringId: Value(rule.id)));
  }

  Future<void> _advanceTo(int id, DateTime last, DateTime? next) {
    return (update(recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        lastDate: Value(toDateKey(last)),
        nextDue: Value(next == null ? null : toDateKey(next)),
      ),
    );
  }

  /// 修改、恢復之後從哪天開始算：開始日期、今天、最後處理那天的隔天，取最晚的。
  DateTime _resumeFrom(RecurringRule rule, DateTime today) {
    var from = _later(parseDateKey(rule.startDate), today);
    if (rule.lastDate != null) {
      final last = parseDateKey(rule.lastDate!);
      from = _later(from, DateTime(last.year, last.month, last.day + 1));
    }
    return from;
  }

  static DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  Future<RecurringRule> _require(int id) async {
    final rule = await findById(id);
    if (rule == null) throw StateError('找不到這項固定收支，可能已經刪除了');
    return rule;
  }

  Future<RecurringRule> _requireDue(int id, DateTime date) async {
    final rule = await _require(id);
    if (rule.nextDue != toDateKey(date)) {
      throw StateError('這一次已經處理過了');
    }
    return rule;
  }

  Future<RecurringRulesCompanion> _validated(
    RecurringEntry entry,
    Schedule schedule,
  ) async {
    final name = entry.name.trim();
    if (name.isEmpty) throw ArgumentError('請輸入名稱');
    if (name.length > 30) throw ArgumentError('名稱最多 30 個字');
    schedule.validate();
    schedule = schedule.resolved();
    // 欄位組合的規則和紀錄一樣，直接用紀錄的檢查（日期隨便給開始日期）。
    final row = await attachedDatabase.transactionsDao.validatedRow(
      type: entry.type,
      amount: entry.amount,
      accountId: entry.accountId,
      toAccountId: entry.toAccountId,
      toAmount: entry.toAmount,
      categoryId: entry.categoryId,
      subcategoryId: entry.subcategoryId,
      date: schedule.start,
      note: entry.note,
    );
    return RecurringRulesCompanion.insert(
      name: name,
      type: entry.type,
      amount: entry.amount,
      accountId: entry.accountId,
      toAccountId: row.toAccountId,
      toAmount: row.toAmount,
      categoryId: row.categoryId,
      subcategoryId: row.subcategoryId,
      note: row.note,
      unit: schedule.unit,
      interval: Value(schedule.interval),
      day: schedule.day,
      month: Value(schedule.unit == RepeatUnit.year ? schedule.month : null),
      startDate: toDateKey(schedule.start),
      endDate: Value(schedule.end == null ? null : toDateKey(schedule.end!)),
      totalCount: Value(schedule.totalCount),
      paidBefore: Value(schedule.paidBefore),
      confirmFirst: Value(entry.confirmFirst),
    );
  }
}
