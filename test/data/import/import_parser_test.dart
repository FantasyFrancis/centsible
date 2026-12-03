import 'package:centsible/data/backup/csv_export.dart';
import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  group('CWMoney', () {
    late ParsedImport parsed;
    setUp(() => parsed = parseImportFile(cwSample()));

    List<ImportEntry> ofType(TransactionType t) =>
        parsed.entries.where((e) => e.type == t).toList();

    test('辨識格式；支出、收入、轉帳的筆數', () {
      expect(parsed.source, ImportSource.cwmoney);
      // 支出：午餐 ×2、轉帳手續費 15、遊戲、飼料、下午茶
      expect(ofType(TransactionType.expense), hasLength(6));
      expect(ofType(TransactionType.income), hasLength(1));
      expect(ofType(TransactionType.transfer), hasLength(2));
    });

    test('三列合成一筆轉帳；0 元手續費略過，有金額的另外記一筆支出', () {
      final transfers = ofType(TransactionType.transfer);
      final card = transfers.firstWhere((e) => e.toAccount == '甲銀信用卡');
      expect(card.account, '數位帳戶');
      expect(card.amount, 3000);
      expect(card.note, '繳卡費');
      expect(card.category, isNull);
      expect(card.rows, [4, 5, 6]);

      final fee = ofType(TransactionType.expense)
          .firstWhere((e) => e.subcategory == '手續費');
      expect(fee.amount, 15);
      expect(fee.account, '數位帳戶');
      expect(fee.category, '金融&保險');
      expect(fee.date, '2026-11-10');
      expect(parsed.zeroFeeRows, 1);
    });

    test('外幣用「小計」四捨五入成台幣', () {
      final game = parsed.entries.firstWhere((e) => e.subcategory == '遊戲');
      expect(game.amount, 101);
      expect(parsed.convertedRows, 1);
    });

    test('備註的換行、逗號都保留；日期轉成 YYYY-MM-DD', () {
      final salary = ofType(TransactionType.income).single;
      expect(salary.note, '十一月\n薪水');
      expect(salary.date, '2026-11-05');
      expect(salary.category, '主動收入');
      expect(salary.subcategory, '薪資');
      expect(
        parsed.entries.firstWhere((e) => e.category == '寵物').note,
        '毛孩,飼料',
      );
    });

    test('無法匯入的列附上列號和原因', () {
      final [amount, transfer] = parsed.problems;
      expect(amount.rows, [14]);
      expect(amount.reason, '看不懂金額');
      expect(transfer.rows, [15]);
      expect(transfer.reason, contains('轉帳資料不完整'));
    });

    test('從舊排到新；同一天的照原本記帳的順序（檔案是新的在前，所以倒過來）', () {
      final dates = [for (final e in parsed.entries) e.date];
      expect(dates, [...dates]..sort());
      expect(dates.first, '2026-10-29');
      // 11/10：檔案裡轉帳在手續費前面（列 7–9），倒過來後手續費在前。
      final nov10 = parsed.entries.where((e) => e.date == '2026-11-10');
      expect(
        [for (final e in nov10) e.type],
        [TransactionType.expense, TransactionType.transfer],
      );
    });

    test('內容完全相同的兩筆：contentKey 相同，指紋不同（第 1、第 2 筆）', () {
      final lunches = parsed.entries.where((e) => e.subcategory == '午餐');
      expect(lunches, hasLength(2));
      expect(lunches.map((e) => e.contentKey).toSet(), hasLength(1));
      expect(lunches.map((e) => e.key).toSet(), hasLength(2));
      expect(lunches.first.key, startsWith('cwmoney:'));
      expect(lunches.first.key, endsWith('#1'));
      expect(lunches.last.key, endsWith('#2'));
    });

    test('同一筆資料在比較新的匯出檔裡，指紋不變（列號變了也一樣）', () {
      final newer = parseImportFile(
        cwSample(
          extraTop: [
            cwRow('2026/11/28', '支出', '飲食', '晚餐', '現金', '200.0'),
            cwRow('2026/11/20', '支出', '飲食', '午餐', '現金', '120.0', note: '便當'),
          ],
        ),
      );
      final oldKeys = {for (final e in parsed.entries) e.key};
      final added = [
        for (final e in newer.entries)
          if (!oldKeys.contains(e.key)) e,
      ];
      // 新增的晚餐，以及 11/20 的第 3 個便當。
      expect(added.map((e) => (e.subcategory, e.key.split('#').last)), [
        ('午餐', '3'),
        ('晚餐', '1'),
      ]);
    });

    test('轉帳的三列順序不同也可以；但金額對不上就是不完整', () {
      final ok = parseImportFile(
        [
          cwHeader,
          ...cwTransfer('2026/11/15', 'A', 'B', '300.0').reversed,
        ].join('\n'),
      );
      expect(ok.entries.single.type, TransactionType.transfer);

      final rows = cwTransfer('2026/11/15', 'A', 'B', '300.0');
      rows[1] = cwRow('2026/11/15', '收入', '', '', 'B', '299.0', transfer: true);
      final bad = parseImportFile([cwHeader, ...rows].join('\n'));
      expect(bad.entries, isEmpty);
      expect(bad.problems.first.reason, contains('轉帳資料不完整'));
    });
  });

  group('上帳了 CSV', () {
    test('匯出的 CSV 可以原樣匯回來', () {
      final account = Account(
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
      final bank = account.copyWith(id: 2, name: '銀行');
      final food = Category(
        id: 1,
        name: '飲食',
        type: CategoryType.expense,
        icon: 'restaurant',
        color: 0,
        sortOrder: 0,
        isDefault: true,
        isHidden: false,
      );
      TransactionEntry entry(TransactionType type, int amount, String note) =>
          TransactionEntry(
            id: 1,
            type: type,
            amount: amount,
            accountId: 1,
            occurredOn: '2026-12-01',
            note: note,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          );
      final csv = transactionsToCsv([
        TransactionDetails(
          entry: entry(TransactionType.expense, 150, '=SUM(A1),"便當"'),
          account: account,
          category: food,
          subcategory: const Subcategory(
            id: 1,
            categoryId: 1,
            name: '午餐',
            sortOrder: 0,
            isHidden: false,
          ),
        ),
        TransactionDetails(
          entry: entry(TransactionType.transfer, 3000, '提款'),
          account: bank,
          toAccount: account,
        ),
      ]);

      final parsed = parseImportFile(csv);
      expect(parsed.source, ImportSource.xiaojizhang);
      expect(parsed.problems, isEmpty);
      final [lunch, transfer] = parsed.entries;
      expect(
        (
          lunch.type,
          lunch.amount,
          lunch.account,
          lunch.category,
          lunch.subcategory,
          lunch.note,
        ),
        (TransactionType.expense, 150, '現金', '飲食', '午餐', '=SUM(A1),"便當"'),
      );
      expect(
        (
          transfer.account,
          transfer.toAccount,
          transfer.category,
          transfer.amount,
        ),
        ('銀行', '現金', null, 3000),
      );
      expect(lunch.key, startsWith('xiaojizhang:'));
    });

    test('寬鬆的寫法：斜線日期、千分位、小數、欄位順序不同', () {
      final parsed = parseImportFile(
        '金額,日期,類型,分類,子分類,帳戶,轉入帳戶,備註\n'
        '"1,234.0",2026/1/5,支出,飲食,,現金,,\n',
      );
      final e = parsed.entries.single;
      expect((e.date, e.amount, e.subcategory), ('2026-01-05', 1234, null));
    });

    test('每一種錯誤都說明原因', () {
      final parsed = parseImportFile(
        '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註\n'
        '2026-02-30,支出,飲食,,現金,,100,\n'
        '2026-12-01,花費,飲食,,現金,,100,\n'
        '2026-12-01,支出,飲食,,現金,,-100,\n'
        '2026-12-01,支出,,,現金,,100,\n'
        '2026-12-01,轉帳,,,現金,,100,\n'
        '2026-12-01,轉帳,,,現金,現金,100,\n'
        '2026-12-01,支出,飲食,,,,100,\n'
        '2026-12-01,支出,${'很' * 21},,現金,,100,\n',
      );
      expect(parsed.entries, isEmpty);
      expect(
        [for (final p in parsed.problems) p.reason],
        [
          contains('看不懂日期'),
          contains('類型應該是'),
          contains('金額要大於 0'),
          '沒有分類',
          '轉帳要有轉入帳戶',
          '轉出與轉入帳戶相同',
          '沒有帳戶',
          contains('名稱太長'),
        ],
      );
    });
  });

  group('看不懂的檔案', () {
    test('空檔案', () {
      expect(() => parseImportFile(''), throwsA(isA<ImportFormatException>()));
    });

    test('其他格式的 CSV', () {
      expect(
        () => parseImportFile('Date,Amount\n2026-12-01,100'),
        throwsA(
          isA<ImportFormatException>().having(
            (e) => e.message,
            'message',
            contains('記帳 App 匯出的 CSV'),
          ),
        ),
      );
    });
  });
}
