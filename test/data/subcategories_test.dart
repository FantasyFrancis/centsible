import 'dart:io';

import 'package:centsible/data/backup/backup_file.dart';
import 'package:centsible/data/backup/backup_service.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/seed.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<Category> category(String name) async {
    for (final type in CategoryType.values) {
      final list = await db.categoriesDao
          .watchByType(type, includeHidden: true)
          .first;
      for (final c in list) {
        if (c.name == name) return c;
      }
    }
    throw StateError('找不到 $name');
  }

  Future<List<Subcategory>> subsOf(String name) async {
    final id = (await category(name)).id;
    return (await db.subcategoriesDao.watchAllGrouped().first)[id] ?? [];
  }

  Future<int> subId(String categoryName, String subName) async =>
      (await subsOf(categoryName)).firstWhere((s) => s.name == subName).id;

  group('預設分類', () {
    test('新安裝：舊記帳 App 的 15 個主分類、72 個子分類，依使用次數排列', () async {
      final expense = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      expect(expense, hasLength(12));
      final grouped = await db.subcategoriesDao.watchAllGrouped().first;
      expect(grouped.values.expand((l) => l), hasLength(72));
      expect((await subsOf('飲食')).map((s) => s.name), [
        '午餐', '晚餐', '飲料', '早餐', '宵夜', '零食&點心', '酒', //
      ]);
      expect((await subsOf('主動收入')).map((s) => s.name), contains('薪資'));
    });

    test('預設分類的名稱都符合規則（20 字以內、不重複）', () {
      for (final c in defaultCategories) {
        expect(c.name.length, lessThanOrEqualTo(20));
        expect(c.subcategories.toSet(), hasLength(c.subcategories.length));
        for (final s in c.subcategories) {
          expect(s.length, lessThanOrEqualTo(20));
        }
      }
    });
  });

  group('子分類管理', () {
    test('新增：去掉空白、排在最後；同一個分類底下不能重複', () async {
      final food = await category('飲食');
      final id = await db.subcategoriesDao.createSubcategory(
        categoryId: food.id,
        name: '  下午茶 ',
      );
      final subs = await subsOf('飲食');
      expect(subs.last.id, id);
      expect(subs.last.name, '下午茶');
      await expectLater(
        db.subcategoriesDao.createSubcategory(categoryId: food.id, name: '午餐'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            '這個分類底下已經有「午餐」',
          ),
        ),
      );
    });

    test('不同分類底下可以同名', () async {
      final transport = await category('交通');
      await db.subcategoriesDao.createSubcategory(
        categoryId: transport.id,
        name: '午餐',
      );
      expect((await subsOf('交通')).last.name, '午餐');
    });

    test('名稱不能空白、不能超過 20 字', () async {
      final food = await category('飲食');
      expect(
        () => db.subcategoriesDao.createSubcategory(
          categoryId: food.id,
          name: '   ',
        ),
        throwsArgumentError,
      );
      expect(
        () => db.subcategoriesDao.createSubcategory(
          categoryId: food.id,
          name: '一' * 21,
        ),
        throwsArgumentError,
      );
    });

    test('改名：保留自己的名稱可以，改成同分類別人的名稱不行', () async {
      final lunch = await subId('飲食', '午餐');
      await db.subcategoriesDao.rename(lunch, '午餐');
      await db.subcategoriesDao.rename(lunch, '中餐');
      expect((await subsOf('飲食')).first.name, '中餐');
      expect(
        () => db.subcategoriesDao.rename(lunch, '晚餐'),
        throwsArgumentError,
      );
    });

    test('隱藏：可以全部隱藏（記帳時本來就可以不選子分類）', () async {
      for (final s in await subsOf('數位服務')) {
        await db.subcategoriesDao.setHidden(s.id, true);
      }
      expect((await subsOf('數位服務')).every((s) => s.isHidden), isTrue);
    });

    test('排序：依新的順序儲存；清單不完整會被拒絕', () async {
      final ids = [for (final s in await subsOf('電信')) s.id];
      final food = await category('電信');
      await db.subcategoriesDao.reorder(food.id, ids.reversed.toList());
      expect((await subsOf('電信')).map((s) => s.name), ['訂閱費', '行動電話費']);
      expect(
        () => db.subcategoriesDao.reorder(food.id, [ids.first]),
        throwsArgumentError,
      );
    });

    test('有紀錄的子分類不能刪除，只能隱藏；沒有紀錄的可以刪除', () async {
      final food = await category('飲食');
      final lunch = await subId('飲食', '午餐');
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      await expectLater(
        db.subcategoriesDao.deleteSubcategory(lunch),
        throwsA(isA<StateError>()),
      );
      final dinner = await subId('飲食', '晚餐');
      await db.subcategoriesDao.deleteSubcategory(dinner);
      expect((await subsOf('飲食')).map((s) => s.name), isNot(contains('晚餐')));
    });

    test('刪除主分類時，它的子分類一起刪除', () async {
      final tax = await category('稅金');
      await db.categoriesDao.deleteCategory(tax.id);
      final grouped = await db.subcategoriesDao.watchAllGrouped().first;
      expect(grouped[tax.id], isNull);
    });
  });

  group('紀錄的子分類', () {
    test('記帳時可以指定子分類，也可以不指定', () async {
      final food = await category('飲食');
      final lunch = await subId('飲食', '午餐');
      final dao = db.transactionsDao;
      await dao.addExpense(
        amount: 150,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      await dao.addExpense(
        amount: 50,
        accountId: 1,
        categoryId: food.id,
        date: DateTime(2026, 12, 2),
      );
      final details = await dao.allDetails();
      expect(details.map((d) => d.categoryLabel), ['飲食・午餐', '飲食']);
    });

    test('子分類必須屬於選的主分類', () async {
      final food = await category('飲食');
      final gas = await subId('交通', '加油費');
      expect(
        () => db.transactionsDao.addExpense(
          amount: 100,
          accountId: 1,
          categoryId: food.id,
          subcategoryId: gas,
          date: DateTime(2026, 12, 2),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            '「加油費」不是「飲食」的子分類',
          ),
        ),
      );
    });

    test('資料庫的觸發器是最後防線：繞過檢查直接寫入也會被擋下', () async {
      final food = await category('飲食');
      final gas = await subId('交通', '加油費');
      expect(
        () => db.customStatement(
          'INSERT INTO transactions (type, amount, account_id, category_id, '
          "subcategory_id, occurred_on) VALUES ('expense', 1, 1, ?, ?, "
          "'2026-12-02')",
          [food.id, gas],
        ),
        throwsA(isA<SqliteException>()),
      );
      // 修改也一樣：把紀錄的主分類改掉，子分類卻還是舊的。
      final lunch = await subId('飲食', '午餐');
      final id = await db.transactionsDao.addExpense(
        amount: 1,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      final transport = await category('交通');
      expect(
        () => db.customStatement(
          'UPDATE transactions SET category_id = ? WHERE id = ?',
          [transport.id, id],
        ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('改成轉帳時，子分類一起清掉', () async {
      final food = await category('飲食');
      final lunch = await subId('飲食', '午餐');
      final id = await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      await db.transactionsDao.replaceEntry(
        id,
        type: TransactionType.transfer,
        amount: 100,
        accountId: 1,
        toAccountId: 2,
        categoryId: food.id,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      final entry = (await db.transactionsDao.allDetails()).single.entry;
      expect(entry.categoryId, isNull);
      expect(entry.subcategoryId, isNull);
    });
  });

  test('0.7.0（版本 1）的備份可以還原：自動升級，子分類是空的', () async {
    final tmp = await Directory.systemTemp.createTemp('xjz-v1-');
    addTearDown(() => tmp.delete(recursive: true));
    // 做一個版本 1 的備份：資料表結構和 0.7.0 一樣。
    final path = '${tmp.path}/old.db';
    final raw = sqlite.sqlite3.open(path);
    raw.execute('''
      CREATE TABLE accounts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL, initial_balance INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0, is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)));
      CREATE TABLE categories (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, is_default INTEGER NOT NULL DEFAULT 0, is_hidden INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE transactions (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, amount INTEGER NOT NULL, account_id INTEGER NOT NULL REFERENCES accounts (id), to_account_id INTEGER NULL REFERENCES accounts (id), category_id INTEGER NULL REFERENCES categories (id), occurred_on TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE budgets (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, category_id INTEGER NULL REFERENCES categories (id), amount INTEGER NOT NULL);
      INSERT INTO accounts (name, type) VALUES ('現金', 'cash'), ('銀行', 'bank');
      INSERT INTO categories (name, type, icon, color, sort_order, is_default) VALUES
        ('食', 'expense', 'restaurant', 4293880832, 0, 1),
        ('衣', 'expense', 'checkroom', 4292418656, 1, 1),
        ('薪資', 'income', 'payments', 4278225275, 0, 1);
      INSERT INTO transactions (type, amount, account_id, category_id, occurred_on, note)
        VALUES ('expense', 120, 1, 1, '2026-11-30', '舊紀錄');
      PRAGMA user_version = 1;
      PRAGMA application_id = ${AppDatabase.applicationId};
    ''');
    raw.close();

    expect(inspectBackup(path).schemaVersion, 1);
    await BackupService(
      db,
      workDir: Directory('${tmp.path}/work'),
    ).restore(path);

    final details = await db.transactionsDao.allDetails();
    expect(details.single.entry.note, '舊紀錄');
    expect(details.single.categoryLabel, '食');
    // 升級時換上 舊記帳 App 的分類；「食」有紀錄，所以隱藏而不是刪除。
    final food = await category('食');
    expect(food.isHidden, isTrue);
    expect((await category('飲食')).isHidden, isFalse);
    expect((await subsOf('飲食')), hasLength(7));
  });
}
