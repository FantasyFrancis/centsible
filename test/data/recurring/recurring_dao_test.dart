import 'package:centsible/core/local_date.dart';
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:centsible/data/import/import_service.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late RecurringDao dao;
  late int food;
  late int salary;
  const cash = 1;
  const bank = 2;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    dao = db.recurringDao;
    food = (await db.categoriesDao.watchByType(CategoryType.expense).first)
        .first
        .id;
    salary = (await db.categoriesDao.watchByType(CategoryType.income).first)
        .first
        .id;
  });
  tearDown(() => db.close());

  DateTime d(String key) => parseDateKey(key);

  RecurringEntry expense({int amount = 500, bool confirm = false}) =>
      RecurringEntry(
        name: '訂閱',
        type: TransactionType.expense,
        amount: amount,
        accountId: cash,
        categoryId: food,
        note: 'Netflix',
        confirmFirst: confirm,
      );

  Schedule monthly(int day, String start, {String? end}) => Schedule(
    unit: RepeatUnit.month,
    day: day,
    start: d(start),
    end: end == null ? null : d(end),
  );

  Future<List<TransactionEntry>> entries() async =>
      (await db.select(db.transactions).get())
        ..sort((a, b) => a.occurredOn.compareTo(b.occurredOn));

  group('新增', () {
    test('第一次是今天或之後；開始日期在過去時預設不補', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-09-01'),
        today: d('2026-12-02'),
      );
      expect((await dao.findById(id))!.nextDue, '2026-12-05');
    });

    test('勾選補上：從開始日期算起，打開 App 時補記', () async {
      await dao.createRule(
        expense(),
        monthly(5, '2026-09-01'),
        today: d('2026-12-02'),
        backfill: true,
      );
      final result = await dao.runDue(d('2026-12-02'));
      expect(result.created, hasLength(3));
      expect(
        [for (final e in await entries()) e.occurredOn],
        ['2026-09-05', '2026-10-05', '2026-11-05'],
      );
    });

    test('欄位檢查和紀錄一樣', () async {
      await expectLater(
        dao.createRule(
          RecurringEntry(
            name: '薪水',
            type: TransactionType.income,
            amount: 100,
            accountId: bank,
            categoryId: food, // 支出分類
          ),
          monthly(5, '2026-12-01'),
          today: d('2026-12-02'),
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        dao.createRule(
          expense().copyWithName('  '),
          monthly(5, '2026-12-01'),
          today: d('2026-12-02'),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('自動記入', () {
    test('到期的記入，下次日期往後推；標記來自哪一項', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      expect((await dao.runDue(d('2026-12-04'))).created, isEmpty);

      final result = await dao.runDue(d('2026-12-05'));
      expect(result.created, hasLength(1));
      final entry = (await entries()).single;
      expect(entry.occurredOn, '2026-12-05');
      expect(entry.amount, 500);
      expect(entry.note, 'Netflix');
      expect(entry.recurringId, id);
      final rule = (await dao.findById(id))!;
      expect(rule.nextDue, '2027-01-05');
      expect(rule.lastDate, '2026-12-05');

      // 同一天再打開一次：不會重複
      expect((await dao.runDue(d('2026-12-05'))).created, isEmpty);
    });

    test('很久沒打開：錯過的全部補上，日期是應該記的那天', () async {
      await dao.createRule(
        expense(),
        monthly(31, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2027-03-15'));
      expect(
        [for (final e in await entries()) e.occurredOn],
        ['2026-12-31', '2027-01-31', '2027-02-28'],
      );
    });

    test('刪掉自動記入的紀錄，不會再補回來', () async {
      await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2026-12-05'));
      await db.transactionsDao.deleteEntry((await entries()).single.id);
      expect((await dao.runDue(d('2026-12-06'))).created, isEmpty);
    });

    test('過了結束日期就結束', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01', end: '2027-01-31'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2027-06-01'));
      expect(await entries(), hasLength(2));
      expect((await dao.findById(id))!.nextDue, isNull);
    });

    test('每週一次、開始日期很早：一次最多補 400 筆', () async {
      await dao.createRule(
        expense(),
        Schedule(unit: RepeatUnit.week, day: 1, start: d('2000-01-01')),
        today: d('2000-01-01'),
      );
      final result = await dao.runDue(d('2026-12-02'));
      expect(result.created, hasLength(RecurringDao.maxCatchUp));
    });

    test('暫停的、要先確認的不會自動記入', () async {
      final paused = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.setPaused(paused, true, today: d('2026-12-01'));
      await dao.createRule(
        expense(confirm: true),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      expect((await dao.runDue(d('2026-12-10'))).created, isEmpty);
    });

    test('不同幣別的轉帳：轉入金額也記進去', () async {
      final yen = await db.accountsDao.createAccount(
        name: '日幣',
        currency: 'JPY',
        exchangeRate: 0.2,
      );
      await dao.createRule(
        RecurringEntry(
          name: '換日幣',
          type: TransactionType.transfer,
          amount: 2000,
          accountId: bank,
          toAccountId: yen,
          toAmount: 1000000,
        ),
        monthly(1, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2026-12-01'));
      final entry = (await entries()).single;
      expect(entry.toAmount, 1000000);
      expect(entry.toAccountId, yen);
    });
  });

  group('到期時先確認', () {
    late int id;
    setUp(() async {
      id = await dao.createRule(
        expense(amount: 800, confirm: true),
        monthly(10, '2026-10-01'),
        today: d('2026-10-01'),
      );
    });

    test('列出到期的每一次', () async {
      final pending = pendingOccurrences(await dao.all(), d('2026-12-10'));
      expect(
        [for (final p in pending) toDateKey(p.date)],
        ['2026-10-10', '2026-11-10', '2026-12-10'],
      );
    });

    test('確認：用改過的金額記入；略過：不記入；都要照順序', () async {
      await dao.confirm(id, d('2026-10-10'), amount: 765);
      await expectLater(
        dao.confirm(id, d('2026-12-10'), amount: 1),
        throwsA(isA<StateError>()),
      );
      await dao.skip(id, d('2026-11-10'));
      final list = await entries();
      expect(list.single.amount, 765);
      expect(list.single.recurringId, id);
      expect((await dao.findById(id))!.nextDue, '2026-12-10');
      expect(pendingOccurrences(await dao.all(), d('2026-12-09')), isEmpty);
    });
  });

  group('暫停、修改、刪除', () {
    test('恢復時不補暫停期間的', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.setPaused(id, true, today: d('2026-12-01'));
      await dao.setPaused(id, false, today: d('2027-03-01'));
      expect((await dao.findById(id))!.nextDue, '2027-03-05');
    });

    test('修改只影響之後；今天已經記過的不會再記一次', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2026-12-05'));
      // 當天改金額，日期不變
      await dao.updateRule(
        id,
        expense(amount: 650),
        monthly(5, '2026-12-01'),
        today: d('2026-12-05'),
      );
      expect((await dao.findById(id))!.nextDue, '2027-01-05');
      expect((await entries()).single.amount, 500); // 已經記入的不變
      await dao.runDue(d('2027-01-05'));
      expect((await entries()).last.amount, 650);
    });

    test('刪除固定收支：已經記入的紀錄保留，不再標記', () async {
      final id = await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await dao.runDue(d('2026-12-05'));
      await dao.deleteRule(id);
      final entry = (await entries()).single;
      expect(entry.recurringId, isNull);
    });
  });

  group('被固定收支用到的不能刪除', () {
    setUp(() async {
      await dao.createRule(
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
    });

    test('帳戶：不能刪除、不能改幣別', () async {
      await expectLater(
        db.accountsDao.deleteAccount(cash),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        db.accountsDao.updateAccount(cash, currency: 'JPY'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('分類', () async {
      await expectLater(
        db.categoriesDao.deleteCategory(food),
        throwsA(isA<StateError>()),
      );
    });

    test('撤銷匯入時，有固定收支用到的新帳戶保留', () async {
      final service = ImportService(db);
      final parsed = parseImportFile(
        '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註\n'
        '2026-11-01,收入,${await _name(db, salary)},,薪轉戶,,30000,',
      );
      final result = await service.run(
        await service.preview(parsed),
        fileName: 'a.csv',
        now: DateTime(2026, 12, 2),
      );
      final account = (await db.select(db.accounts).get()).firstWhere(
        (a) => a.name == '薪轉戶',
      );
      await dao.createRule(
        RecurringEntry(
          name: '薪水',
          type: TransactionType.income,
          amount: 30000,
          accountId: account.id,
          categoryId: salary,
        ),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      await service.undo(result.batchId);
      expect(
        (await db.select(db.accounts).get()).map((a) => a.name),
        contains('薪轉戶'),
      );
    });
  });
  group('共幾期（階段 18）', () {
    Schedule counted(String start, int total, {int paid = 0}) => Schedule(
      unit: RepeatUnit.month,
      day: 5,
      start: d(start),
      totalCount: total,
      paidBefore: paid,
    );

    test('存下總期數、已繳期數，結束日期換算成最後一期', () async {
      final id = await dao.createRule(
        expense(amount: 5000),
        counted('2026-12-01', 60, paid: 24),
        today: d('2026-12-01'),
      );
      final rule = (await dao.findById(id))!;
      expect(rule.totalCount, 60);
      expect(rule.paidBefore, 24);
      expect(rule.endDate, '2029-11-05');
      expect(rule.nextDue, '2026-12-05');
    });

    test('記完最後一期就結束，不會多記', () async {
      final id = await dao.createRule(
        expense(),
        counted('2026-10-01', 3),
        today: d('2026-10-01'),
      );
      final result = await dao.runDue(d('2027-06-01'));
      expect(result.created, hasLength(3));
      expect((await entries()).map((e) => e.occurredOn), [
        '2026-10-05',
        '2026-11-05',
        '2026-12-05',
      ]);
      expect((await dao.findById(id))!.nextDue, isNull);
    });

    test('修改：改成不結束時清掉期數', () async {
      final id = await dao.createRule(
        expense(),
        counted('2026-12-01', 12),
        today: d('2026-12-01'),
      );
      await dao.updateRule(
        id,
        expense(),
        monthly(5, '2026-12-01'),
        today: d('2026-12-01'),
      );
      final rule = (await dao.findById(id))!;
      expect(rule.totalCount, isNull);
      expect(rule.paidBefore, 0);
      expect(rule.endDate, isNull);
    });

    test('已繳期數不能大於等於總期數', () async {
      await expectLater(
        dao.createRule(
          expense(),
          counted('2026-12-01', 12, paid: 12),
          today: d('2026-12-01'),
        ),
        throwsArgumentError,
      );
    });
  });
}

Future<String> _name(AppDatabase db, int categoryId) async =>
    (await db.categoriesDao.findById(categoryId))!.name;

extension on RecurringEntry {
  RecurringEntry copyWithName(String name) => RecurringEntry(
    name: name,
    type: type,
    amount: amount,
    accountId: accountId,
    toAccountId: toAccountId,
    toAmount: toAmount,
    categoryId: categoryId,
    subcategoryId: subcategoryId,
    note: note,
    confirmFirst: confirmFirst,
  );
}
