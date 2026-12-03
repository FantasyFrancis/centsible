import 'package:centsible/core/local_date.dart';
import 'package:centsible/data/database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  // 每個測試都用全新的記憶體資料庫，彼此不會互相影響。
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> categoryId(String name, CategoryType type) async {
    final list = await db.categoriesDao.watchByType(type).first;
    return list.firstWhere((c) => c.name == name).id;
  }

  Future<Map<String, int>> balances() async {
    final list = await db.accountsDao.watchBalances().first;
    return {for (final item in list) item.account.name: item.balance};
  }

  group('預設資料', () {
    test('建立 7 個支出分類、3 個收入分類', () async {
      final expense = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      expect(expense.map((c) => c.name), [
        '飲食', '交通', '購物', '娛樂', '數位服務', '電信', //
        '醫療&健康', '學習', '送禮&捐贈', '金融&保險', '稅金', '其他雜項', //
      ]);
      expect(income.map((c) => c.name), ['主動收入', '被動收入', '意外收入']);
    });

    test('建立現金、銀行兩個帳戶，餘額為 0', () async {
      expect(await balances(), {'現金': 0, '銀行': 0});
    });
  });

  group('餘額計算', () {
    test('期初餘額 + 收入 − 支出，轉帳一出一進', () async {
      final accounts = await db.accountsDao.watchBalances().first;
      final cash = accounts.firstWhere((a) => a.account.name == '現金').account;
      final bank = accounts.firstWhere((a) => a.account.name == '銀行').account;
      await db.accountsDao.updateAccount(bank.id, initialBalance: 10000);

      final day = DateTime(2026, 12, 2);
      await db.transactionsDao.addIncome(
        amount: 50000,
        accountId: bank.id,
        categoryId: await categoryId('主動收入', CategoryType.income),
        date: day,
      );
      await db.transactionsDao.addTransfer(
        amount: 3000,
        fromAccountId: bank.id,
        toAccountId: cash.id,
        date: day,
      );
      await db.transactionsDao.addExpense(
        amount: 120,
        accountId: cash.id,
        categoryId: await categoryId('飲食', CategoryType.expense),
        date: day,
      );

      // 銀行：10000 + 50000 − 3000；現金：3000 − 120
      expect(await balances(), {'現金': 2880, '銀行': 57000});
    });

    test('刪除紀錄後餘額回復', () async {
      final cash = (await db.accountsDao.watchBalances().first).first.account;
      final id = await db.transactionsDao.addExpense(
        amount: 500,
        accountId: cash.id,
        categoryId: await categoryId('電信', CategoryType.expense),
        date: DateTime(2026, 12, 2),
      );
      expect((await balances())['現金'], -500);
      await db.transactionsDao.deleteEntry(id);
      expect((await balances())['現金'], 0);
    });

    test('封存的帳戶預設不列出', () async {
      final bank = (await db.accountsDao.watchBalances().first).last.account;
      await db.accountsDao.setArchived(bank.id, true);
      expect((await balances()).keys, ['現金']);
      final all = await db.accountsDao
          .watchBalances(includeArchived: true)
          .first;
      expect(all, hasLength(2));
    });
  });

  group('資料驗證', () {
    test('金額必須大於 0', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      expect(
        () => db.transactionsDao.addExpense(
          amount: 0,
          accountId: 1,
          categoryId: food,
          date: DateTime(2026, 12, 2),
        ),
        throwsArgumentError,
      );
    });

    test('支出不能用收入分類', () async {
      final salary = await categoryId('主動收入', CategoryType.income);
      expect(
        () => db.transactionsDao.addExpense(
          amount: 100,
          accountId: 1,
          categoryId: salary,
          date: DateTime(2026, 12, 2),
        ),
        throwsArgumentError,
      );
    });

    test('轉帳的轉出與轉入帳戶不能相同', () {
      expect(
        () => db.transactionsDao.addTransfer(
          amount: 100,
          fromAccountId: 1,
          toAccountId: 1,
          date: DateTime(2026, 12, 2),
        ),
        throwsArgumentError,
      );
    });

    test('繞過 DAO 直接寫入錯誤資料，資料庫的 CHECK 也會擋下', () async {
      // 轉帳卻帶了分類，違反 customConstraints。
      final insert = db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              type: TransactionType.transfer,
              amount: 100,
              accountId: 1,
              toAccountId: const Value(2),
              categoryId: const Value(1),
              occurredOn: '2026-12-02',
            ),
          );
      await expectLater(insert, throwsA(isA<SqliteException>()));
    });

    test('外鍵：不存在的帳戶寫不進去', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await expectLater(
        db.transactionsDao.addExpense(
          amount: 100,
          accountId: 999,
          categoryId: food,
          date: DateTime(2026, 12, 2),
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('依月份查詢', () {
    test('只回傳該月份，日期新的在前', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      for (final date in [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 31),
        DateTime(2027, 1, 1),
      ]) {
        await db.transactionsDao.addExpense(
          amount: 100,
          accountId: 1,
          categoryId: food,
          date: date,
        );
      }
      final december = await db.transactionsDao.watchMonth(2026, 12).first;
      expect(december.map((t) => t.occurredOn), ['2026-12-31', '2026-12-01']);
    });
  });

  group('分類', () {
    test('有紀錄的分類不能刪除，只能隱藏', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 2),
      );
      expect(() => db.categoriesDao.deleteCategory(food), throwsStateError);

      await db.categoriesDao.setHidden(food, true);
      final visible = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      expect(visible.map((c) => c.name), isNot(contains('飲食')));
    });

    test('新增的分類排在最後', () async {
      await db.categoriesDao.createCategory(
        name: '寵物',
        type: CategoryType.expense,
        icon: 'pets',
        color: 0xFF795548,
      );
      final list = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      expect(list.last.name, '寵物');
    });
  });

  group('預算', () {
    test('總預算重複設定只會更新，不會多一筆', () async {
      await db.budgetsDao.setBudget(amount: 20000);
      await db.budgetsDao.setBudget(amount: 25000);
      final food = await categoryId('飲食', CategoryType.expense);
      await db.budgetsDao.setBudget(categoryId: food, amount: 6000);

      final budgets = await db.budgetsDao.watchAll().first;
      expect(budgets, hasLength(2));
      expect(budgets.firstWhere((b) => b.categoryId == null).amount, 25000);
    });

    test('資料庫唯一索引擋下第二筆總預算', () async {
      await db.budgetsDao.setBudget(amount: 20000);
      await expectLater(
        db.into(db.budgets).insert(BudgetsCompanion.insert(amount: 1)),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('明細查詢與編輯', () {
    test('watchMonthDetails 附上帳戶、轉入帳戶與分類', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      final day = DateTime(2026, 12, 2);
      await db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food,
        date: day,
      );
      await db.transactionsDao.addTransfer(
        amount: 3000,
        fromAccountId: 2,
        toAccountId: 1,
        date: day,
      );

      final list = await db.transactionsDao.watchMonthDetails(2026, 12).first;
      // 同一天：後新增的轉帳排在前面。
      final transfer = list[0];
      expect(transfer.account.name, '銀行');
      expect(transfer.toAccount?.name, '現金');
      expect(transfer.category, isNull);

      final expense = list[1];
      expect(expense.account.name, '現金');
      expect(expense.toAccount, isNull);
      expect(expense.category?.name, '飲食');
    });

    test('replaceEntry 把支出改成轉帳，分類會被清掉', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      final id = await db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 2),
      );

      await db.transactionsDao.replaceEntry(
        id,
        type: TransactionType.transfer,
        amount: 500,
        accountId: 1,
        toAccountId: 2,
        categoryId: food, // 表單可能還留著舊的分類，DAO 要負責清掉
        date: DateTime(2026, 12, 3),
      );

      final entry =
          (await db.transactionsDao.watchMonth(2026, 12).first).single;
      expect(entry.type, TransactionType.transfer);
      expect(entry.categoryId, isNull);
      expect(entry.toAccountId, 2);
      expect(entry.amount, 500);
      expect(entry.occurredOn, '2026-12-03');
      expect(await balances(), {'現金': -500, '銀行': 500});
    });

    test('replaceEntry 改成支出卻沒有分類，會被擋下', () async {
      final id = await db.transactionsDao.addTransfer(
        amount: 100,
        fromAccountId: 1,
        toAccountId: 2,
        date: DateTime(2026, 12, 2),
      );
      expect(
        () => db.transactionsDao.replaceEntry(
          id,
          type: TransactionType.expense,
          amount: 100,
          accountId: 1,
          date: DateTime(2026, 12, 2),
        ),
        throwsArgumentError,
      );
    });

    test('replaceEntry 找不到紀錄時丟出 StateError', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      expect(
        () => db.transactionsDao.replaceEntry(
          999,
          type: TransactionType.expense,
          amount: 100,
          accountId: 1,
          categoryId: food,
          date: DateTime(2026, 12, 2),
        ),
        throwsStateError,
      );
    });

    test('備註前後的空白會被去掉', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 2),
        note: '  午餐  ',
      );
      final entry =
          (await db.transactionsDao.watchMonth(2026, 12).first).single;
      expect(entry.note, '午餐');
    });
  });

  group('帳戶管理', () {
    test('新增帳戶：名稱去掉空白、排在最後、餘額等於期初餘額', () async {
      await db.accountsDao.createAccount(
        name: '  悠遊卡 ',
        type: AccountType.other,
        initialBalance: 500,
      );
      final list = await db.accountsDao.watchBalances().first;
      expect(list.map((a) => a.account.name), ['現金', '銀行', '悠遊卡']);
      expect(list.last.balance, 500);
    });

    test('信用卡可以有負的期初餘額', () async {
      await db.accountsDao.createAccount(
        name: '信用卡',
        type: AccountType.credit,
        initialBalance: -5000,
      );
      expect((await balances())['信用卡'], -5000);
    });

    test('名稱不能是空白', () {
      expect(
        () => db.accountsDao.createAccount(name: '   ', type: AccountType.cash),
        throwsArgumentError,
      );
    });

    test('名稱不能和其他帳戶重複，已封存的也算', () async {
      final bank = (await db.accountsDao.watchBalances().first).last.account;
      await db.accountsDao.setArchived(bank.id, true);
      expect(
        () => db.accountsDao.createAccount(name: '銀行', type: AccountType.bank),
        throwsArgumentError,
      );
    });

    test('修改時保留自己的名稱可以，改成別人的名稱不行', () async {
      final cash = (await db.accountsDao.watchBalances().first).first.account;
      await db.accountsDao.updateAccount(
        cash.id,
        name: '現金',
        initialBalance: 1000,
      );
      expect((await balances())['現金'], 1000);
      expect(
        () => db.accountsDao.updateAccount(cash.id, name: '銀行'),
        throwsArgumentError,
      );
    });

    test('至少要保留一個使用中的帳戶', () async {
      final list = await db.accountsDao.watchBalances().first;
      await db.accountsDao.setArchived(list.last.account.id, true); // 封存銀行
      expect(
        () => db.accountsDao.setArchived(list.first.account.id, true),
        throwsStateError,
      );
      // 取消封存不受限制
      await db.accountsDao.setArchived(list.last.account.id, false);
      expect((await balances()).keys, ['現金', '銀行']);
    });

    test('有紀錄的帳戶不能刪除，轉入也算', () async {
      final list = await db.accountsDao.watchBalances().first;
      final bankId = list.last.account.id;
      await db.transactionsDao.addTransfer(
        amount: 100,
        fromAccountId: list.first.account.id,
        toAccountId: bankId,
        date: DateTime(2026, 12, 2),
      );
      expect(await db.accountsDao.isInUse(bankId), isTrue);
      expect(() => db.accountsDao.deleteAccount(bankId), throwsStateError);
    });

    test('沒有紀錄的帳戶可以刪除，但不能刪掉最後一個使用中的帳戶', () async {
      final list = await db.accountsDao.watchBalances().first;
      await db.accountsDao.deleteAccount(list.last.account.id);
      expect((await balances()).keys, ['現金']);
      expect(
        () => db.accountsDao.deleteAccount(list.first.account.id),
        throwsStateError,
      );
    });
  });

  group('分類管理', () {
    Future<List<String>> names(CategoryType type) async => [
      for (final c
          in await db.categoriesDao
              .watchByType(type, includeHidden: true)
              .first)
        c.name,
    ];

    test('新增分類：名稱去掉空白，同類型不能重複', () async {
      await db.categoriesDao.createCategory(
        name: ' 寵物 ',
        type: CategoryType.expense,
        icon: 'pets',
        color: 0xFF795548,
      );
      expect((await names(CategoryType.expense)).last, '寵物');
      expect(
        () => db.categoriesDao.createCategory(
          name: '寵物',
          type: CategoryType.expense,
          icon: 'pets',
          color: 0xFF795548,
        ),
        throwsArgumentError,
      );
    });

    test('不同類型可以同名：支出也能有「薪資」', () async {
      await db.categoriesDao.createCategory(
        name: '主動收入',
        type: CategoryType.expense,
        icon: 'work',
        color: 0xFF757575,
      );
      expect(await names(CategoryType.expense), contains('主動收入'));
    });

    test('修改：保留自己的名稱可以，改成同類型別人的名稱不行', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await db.categoriesDao.updateCategory(
        food,
        name: '飲食',
        icon: 'local_cafe',
        color: 0xFF000000,
      );
      final updated = await db.categoriesDao.findById(food);
      expect(updated!.icon, 'local_cafe');
      expect(updated.color, 0xFF000000);
      expect(
        () => db.categoriesDao.updateCategory(food, name: '交通'),
        throwsArgumentError,
      );
    });

    test('改名後，舊紀錄顯示新名稱', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 2),
      );
      await db.categoriesDao.updateCategory(food, name: '餐飲');
      final list = await db.transactionsDao.watchMonthDetails(2026, 12).first;
      expect(list.single.category?.name, '餐飲');
    });

    test('每種類型至少要保留一個顯示中的分類', () async {
      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      await db.categoriesDao.setHidden(income[0].id, true);
      await db.categoriesDao.setHidden(income[1].id, true);
      expect(
        () => db.categoriesDao.setHidden(income[2].id, true),
        throwsStateError,
      );
      // 支出分類不受影響
      final food = await categoryId('飲食', CategoryType.expense);
      await db.categoriesDao.setHidden(food, true);
    });

    test('拖拉排序：依新的順序儲存', () async {
      final list = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      // 薪資、獎金、其他 → 其他、薪資、獎金
      await db.categoriesDao.reorder(CategoryType.income, [
        list[2].id,
        list[0].id,
        list[1].id,
      ]);
      expect(await names(CategoryType.income), ['意外收入', '主動收入', '被動收入']);
    });

    test('排序清單少了分類或混入別的類型，會被拒絕', () async {
      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      final food = await categoryId('飲食', CategoryType.expense);
      expect(
        () => db.categoriesDao.reorder(CategoryType.income, [
          income[0].id,
          income[1].id,
        ]),
        throwsArgumentError,
      );
      expect(
        () => db.categoriesDao.reorder(CategoryType.income, [
          income[0].id,
          income[1].id,
          food,
        ]),
        throwsArgumentError,
      );
    });

    test('有預算的分類也不能刪除', () async {
      final food = await categoryId('飲食', CategoryType.expense);
      await db.budgetsDao.setBudget(categoryId: food, amount: 5000);
      expect(() => db.categoriesDao.deleteCategory(food), throwsStateError);
    });

    test('沒被使用的分類可以刪除', () async {
      final id = await db.categoriesDao.createCategory(
        name: '暫時的',
        type: CategoryType.expense,
        icon: 'pets',
        color: 0xFF757575,
      );
      await db.categoriesDao.deleteCategory(id);
      expect(await names(CategoryType.expense), isNot(contains('暫時的')));
    });
  });

  group('日期工具', () {
    test('toDateKey 與 parseDateKey 互轉', () {
      expect(toDateKey(DateTime(2026, 3, 5, 23, 59)), '2026-03-05');
      expect(parseDateKey('2026-03-05'), DateTime(2026, 3, 5));
    });

    test('12 月的範圍會跨到隔年', () {
      expect(monthRange(2026, 12), (start: '2026-12-01', end: '2027-01-01'));
    });
  });
}
