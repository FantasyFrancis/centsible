// 階段 10：帳戶群組、外幣帳戶、計入總資產。
import 'package:centsible/data/backup/csv_export.dart';
import 'package:centsible/data/daos/accounts_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:centsible/features/accounts/account_view_settings.dart';
import 'package:centsible/features/accounts/accounts_page.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<Map<String, AccountWithBalance>> balances() async => {
    for (final b
        in await db.accountsDao.watchBalances(includeArchived: true).first)
      b.account.name: b,
  };

  Future<AccountGroup> groupNamed(String name) async =>
      (await db.accountGroupsDao.all()).firstWhere((g) => g.name == name);

  group('帳戶群組', () {
    test('預設四個群組；新增的排在最後；名稱檢查', () async {
      final id = await db.accountGroupsDao.createGroup(
        name: ' 儲值卡 ',
        icon: 'stored',
      );
      final names = [for (final g in await db.accountGroupsDao.all()) g.name];
      expect(names, ['現金', '銀行', '信用卡', '其他', '儲值卡']);
      expect(
        () => db.accountGroupsDao.createGroup(name: '儲值卡', icon: 'x'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => db.accountGroupsDao.createGroup(name: '  ', icon: 'x'),
        throwsA(isA<ArgumentError>()),
      );
      await db.accountGroupsDao.updateGroup(id, name: '電子票證', icon: 'epay');
      expect((await groupNamed('電子票證')).icon, 'epay');
    });

    test('排序', () async {
      final groups = await db.accountGroupsDao.all();
      await db.accountGroupsDao.reorder([
        for (final g in groups.reversed) g.id,
      ]);
      expect(
        [for (final g in await db.accountGroupsDao.all()) g.name],
        ['其他', '信用卡', '銀行', '現金'],
      );
    });

    test('有帳戶的群組不能刪除；空的可以', () async {
      await expectLater(
        db.accountGroupsDao.deleteGroup((await groupNamed('現金')).id),
        throwsA(isA<StateError>()),
      );
      await db.accountGroupsDao.deleteGroup((await groupNamed('信用卡')).id);
      expect((await db.accountGroupsDao.all()).length, 3);
    });

    test('新增帳戶：種類跟著群組；沒指定群組時依種類放進預設群組', () async {
      final credit = await groupNamed('信用卡');
      await db.accountsDao.createAccount(name: '甲銀信用卡', groupId: credit.id);
      await db.accountsDao.createAccount(name: '薪轉活存', type: AccountType.bank);
      final b = await balances();
      expect(b['甲銀信用卡']!.account.type, AccountType.credit);
      expect(b['薪轉活存']!.account.groupId, (await groupNamed('銀行')).id);
    });

    test('調整帳戶順序', () async {
      final b = await balances();
      await db.accountsDao.reorder([b['銀行']!.account.id, b['現金']!.account.id]);
      final list = await db.accountsDao.watchBalances().first;
      // 兩個帳戶在不同群組，群組順序優先：現金群組仍在前面。
      expect(list.first.account.name, '現金');
      expect((await balances())['銀行']!.account.sortOrder, 0);
    });
  });

  group('外幣帳戶', () {
    late int yen;
    late int cash;

    setUp(() async {
      yen = await db.accountsDao.createAccount(
        name: '日幣帳戶',
        currency: 'JPY',
        exchangeRate: 0.21,
        initialBalance: 1000000, // ¥10,000
      );
      cash = (await balances())['現金']!.account.id;
    });

    test('餘額是外幣；台幣價值依匯率換算', () async {
      final b = (await balances())['日幣帳戶']!;
      expect(b.balance, 1000000);
      expect(b.twdBalance, 2100);
    });

    test('匯率必須大於 0', () async {
      expect(
        () => db.accountsDao.createAccount(
          name: '美金',
          currency: 'USD',
          exchangeRate: 0,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('不同幣別的轉帳：必須填轉入金額，兩邊各自用自己的幣別', () async {
      await expectLater(
        db.transactionsDao.addTransfer(
          amount: 2000,
          fromAccountId: cash,
          toAccountId: yen,
          date: DateTime(2026, 12, 1),
        ),
        throwsA(isA<ArgumentError>()),
      );
      await db.transactionsDao.addTransfer(
        amount: 2000,
        fromAccountId: cash,
        toAccountId: yen,
        toAmount: 950000, // ¥9,500
        date: DateTime(2026, 12, 1),
      );
      final b = await balances();
      expect(b['現金']!.balance, -2000);
      expect(b['日幣帳戶']!.balance, 1950000);

      final details = await db.transactionsDao.allDetails();
      expect(details.single.receivedAmount, 950000);
      expect(details.single.twdAmount, 2000);
    });

    test('相同幣別的轉帳不存轉入金額', () async {
      final bank = (await balances())['銀行']!.account.id;
      await db.transactionsDao.addTransfer(
        amount: 500,
        fromAccountId: cash,
        toAccountId: bank,
        toAmount: 999,
        date: DateTime(2026, 12, 1),
      );
      final details = await db.transactionsDao.allDetails();
      expect(details.single.entry.toAmount, isNull);
      expect((await balances())['銀行']!.balance, 500);
    });

    test('外幣支出在統計裡用台幣價值', () async {
      final food =
          (await db.categoriesDao.watchByType(CategoryType.expense).first)
              .first
              .id;
      await db.transactionsDao.addExpense(
        amount: 148000, // ¥1,480
        accountId: yen,
        categoryId: food,
        date: DateTime(2026, 12, 1),
      );
      final details = await db.transactionsDao.allDetails();
      expect(details.single.twdAmount, 311); // 1480 × 0.21 = 310.8
    });

    test('已有紀錄的帳戶不能改幣別；匯率可以改', () async {
      final food =
          (await db.categoriesDao.watchByType(CategoryType.expense).first)
              .first
              .id;
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: yen,
        categoryId: food,
        date: DateTime(2026, 12, 1),
      );
      await expectLater(
        db.accountsDao.updateAccount(yen, currency: 'USD'),
        throwsA(isA<ArgumentError>()),
      );
      await db.accountsDao.updateAccount(yen, exchangeRate: 0.2);
      expect((await balances())['日幣帳戶']!.account.exchangeRate, 0.2);
    });

    test('CSV 匯出外幣金額與轉入金額，可以原樣匯回來', () async {
      await db.transactionsDao.addTransfer(
        amount: 2000,
        fromAccountId: cash,
        toAccountId: yen,
        toAmount: 950050,
        date: DateTime(2026, 12, 1),
      );
      final csv = transactionsToCsv(await db.transactionsDao.allDetails());
      expect(csv, contains('2026-12-01,轉帳,,,現金,日幣帳戶,2000,,9500.50'));
      final parsed = parseImportFile(csv.substring(1));
      final entry = parsed.entries.single;
      expect(entry.foreignAmount, 2000);
      expect(entry.toForeignAmount, 9500.5);
    });
  });

  group('淨資產與排序', () {
    test('只算計入總資產的帳戶；外幣用台幣價值；封存的也算', () async {
      final b = await balances();
      await db.accountsDao.updateAccount(
        b['現金']!.account.id,
        initialBalance: 1000,
      );
      await db.accountsDao.createAccount(
        name: '信用卡',
        type: AccountType.credit,
        initialBalance: -300,
      );
      await db.accountsDao.createAccount(
        name: '日幣',
        currency: 'JPY',
        exchangeRate: 0.2,
        initialBalance: 500000, // ¥5,000 = $1,000
      );
      await db.accountsDao.createAccount(
        name: '朋友代管',
        initialBalance: 9999,
        includeInTotal: false,
      );
      final archived = await db.accountsDao.createAccount(
        name: '舊帳戶',
        initialBalance: 50,
      );
      await db.accountsDao.setArchived(archived, true);

      final totals = netWorthOf((await balances()).values);
      expect(totals, (assets: 2050, liabilities: -300, net: 1750));
    });

    test('依名稱、依餘額排序；自訂順序不變', () async {
      await db.accountsDao.createAccount(name: 'B 帳戶', initialBalance: 10);
      await db.accountsDao.createAccount(name: 'a 帳戶', initialBalance: 30);
      await db.accountsDao.createAccount(name: 'C 帳戶', initialBalance: 20);
      final list = [
        for (final b in await db.accountsDao.watchBalances().first)
          if (b.account.name.contains('帳戶')) b,
      ];
      List<String> names(AccountSort sort) => [
        for (final b in sortAccounts(list, sort)) b.account.name,
      ];
      expect(names(AccountSort.custom), ['B 帳戶', 'a 帳戶', 'C 帳戶']);
      expect(names(AccountSort.name), ['a 帳戶', 'B 帳戶', 'C 帳戶']);
      expect(names(AccountSort.balance), ['a 帳戶', 'C 帳戶', 'B 帳戶']);
    });
  });
}
