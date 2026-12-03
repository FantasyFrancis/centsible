import 'package:centsible/data/backup/csv_export.dart';
import 'package:centsible/data/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('csvField：一個欄位的寫法', () {
    test('一般文字照原樣', () {
      expect(csvField('早餐'), '早餐');
      expect(csvField(''), '');
    });

    test('有逗號、換行時用雙引號包起來', () {
      expect(csvField('早餐, 加蛋'), '"早餐, 加蛋"');
      expect(csvField('第一行\n第二行'), '"第一行\n第二行"');
      expect(csvField('a\rb'), '"a\rb"');
    });

    test('裡面的雙引號寫兩次', () {
      expect(csvField('他說"好"'), '"他說""好"""');
    });

    test('= + - @ 開頭的文字加上單引號，Excel 才不會當成公式', () {
      expect(csvField('=1+1'), "'=1+1");
      expect(csvField('+886'), "'+886");
      expect(csvField('-50 退款'), "'-50 退款");
      expect(csvField('@某人'), "'@某人");
      expect(csvField('=SUM(A1,B1)'), "\"'=SUM(A1,B1)\"");
    });
  });

  test('匯出全部紀錄：BOM、CRLF、由舊到新、三種類型、子分類', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final expense = await db.categoriesDao
        .watchByType(CategoryType.expense)
        .first;
    final income = await db.categoriesDao
        .watchByType(CategoryType.income)
        .first;
    final dao = db.transactionsDao;
    await dao.addIncome(
      amount: 50000,
      accountId: 2,
      categoryId: income.first.id,
      date: DateTime(2026, 12, 5),
    );
    final breakfast =
        (await db.subcategoriesDao.watchAllGrouped().first)[expense.first.id]!
            .firstWhere((s) => s.name == '早餐');
    await dao.addExpense(
      amount: 120,
      accountId: 1,
      categoryId: expense.first.id,
      subcategoryId: breakfast.id,
      date: DateTime(2026, 11, 30),
      note: '早餐, 加蛋',
    );
    await dao.addTransfer(
      amount: 3000,
      fromAccountId: 2,
      toAccountId: 1,
      date: DateTime(2026, 12, 1),
    );

    final csv = transactionsToCsv(await dao.allDetails());
    expect(csv, startsWith('﻿'));
    expect(csv.substring(1).split('\r\n'), [
      '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註,轉入金額',
      '2026-11-30,支出,飲食,早餐,現金,,120,"早餐, 加蛋",',
      '2026-12-01,轉帳,,,銀行,現金,3000,,',
      '2026-12-05,收入,主動收入,,銀行,,50000,,',
      '',
    ]);
  });
}
