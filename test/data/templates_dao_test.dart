import 'package:centsible/data/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late int cash;
  late int bank;
  late int food;
  late int breakfast;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cash = await db.accountsDao.createAccount(
      name: '測試錢包',
      type: AccountType.cash,
    );
    bank = await db.accountsDao.createAccount(
      name: '測試銀行',
      type: AccountType.bank,
    );
    food = (await db.categoriesDao.watchByType(CategoryType.expense).first)
        .firstWhere((c) => c.name == '飲食')
        .id;
    breakfast = (await db.subcategoriesDao.watchAllGrouped().first)[food]!
        .firstWhere((s) => s.name == '早餐')
        .id;
  });
  tearDown(() => db.close());

  Future<int> breakfastTemplate([String name = '早餐']) =>
      db.templatesDao.createTemplate(
        name: name,
        type: TransactionType.expense,
        amount: 60,
        accountId: cash,
        categoryId: food,
        subcategoryId: breakfast,
        note: '蛋餅',
      );

  group('常用範本（階段 19）', () {
    test('新增的放在最後面，可以重新排序', () async {
      final a = await breakfastTemplate('早餐');
      final b = await breakfastTemplate('午餐');
      expect((await db.templatesDao.watchAll().first).map((t) => t.id), [a, b]);
      await db.templatesDao.reorder([b, a]);
      expect((await db.templatesDao.watchAll().first).map((t) => t.id), [b, a]);
    });

    test('欄位的檢查和紀錄一樣', () async {
      expect(
        () => db.templatesDao.createTemplate(
          name: '轉帳',
          type: TransactionType.transfer,
          amount: 100,
          accountId: cash,
          toAccountId: cash,
        ),
        throwsA(anything),
      );
      expect(
        () => db.templatesDao.createTemplate(
          name: '  ',
          type: TransactionType.expense,
          amount: 60,
          accountId: cash,
          categoryId: food,
        ),
        throwsArgumentError,
      );
      final id = await db.templatesDao.createTemplate(
        name: '存錢',
        type: TransactionType.transfer,
        amount: 1000,
        accountId: cash,
        toAccountId: bank,
      );
      expect((await db.templatesDao.watchAll().first).single.toAccountId, bank);
      expect(id, isPositive);
    });

    test('用範本記一筆：日期用指定的那天，其他欄位照範本', () async {
      await breakfastTemplate();
      final t = (await db.templatesDao.watchAll().first).single;
      final id = await db.templatesDao.record(t, DateTime(2026, 12, 16));
      final entry = (await db.transactionsDao.detailsByIds([id])).single.entry;
      expect(entry.amount, 60);
      expect(entry.occurredOn, '2026-12-16');
      expect(entry.subcategoryId, breakfast);
      expect(entry.note, '蛋餅');
    });

    test('改名稱和金額', () async {
      final id = await breakfastTemplate();
      await db.templatesDao.updateTemplate(id, name: '早午餐', amount: 120);
      final t = (await db.templatesDao.watchAll().first).single;
      expect((t.name, t.amount), ('早午餐', 120));
      expect(
        () => db.templatesDao.updateTemplate(id, name: '早午餐', amount: 0),
        throwsArgumentError,
      );
    });

    test('帳戶刪除時，用到它的範本一起刪除', () async {
      await breakfastTemplate();
      await db.accountsDao.deleteAccount(cash);
      expect(await db.templatesDao.watchAll().first, isEmpty);
    });

    test('最多 30 個', () async {
      for (var i = 0; i < 30; i++) {
        await breakfastTemplate('範本$i');
      }
      expect(() => breakfastTemplate('再一個'), throwsStateError);
    });
  });
}
