// 階段 16：帳戶明細（每一筆之後的餘額、某個月或全部紀錄）與帳號末碼。
import 'package:centsible/data/database.dart';
import 'package:centsible/features/accounts/account_detail_page.dart';
import 'package:centsible/features/accounts/account_ledger.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  /// 銀行（id 2）期初 10,000：
  /// 11/05 薪水 +52,000 → 62,000；11/15 提款到現金 -3,000 → 59,000；
  /// 12/01 午餐 -500 → 58,500；12/01 現金存回 +200 → 58,700。
  Future<void> seed() async {
    final cats = await db.select(db.categories).get();
    int cat(String name) => cats.firstWhere((c) => c.name == name).id;
    await (db.update(db.accounts)..where((a) => a.id.equals(2))).write(
      const AccountsCompanion(initialBalance: Value(10000)),
    );
    final dao = db.transactionsDao;
    await dao.addIncome(
      amount: 52000,
      accountId: 2,
      categoryId: cat('主動收入'),
      date: DateTime(2026, 11, 5),
      note: '薪水',
    );
    await dao.addTransfer(
      amount: 3000,
      fromAccountId: 2,
      toAccountId: 1,
      date: DateTime(2026, 11, 15),
      note: '提款',
    );
    await dao.addExpense(
      amount: 500,
      accountId: 2,
      categoryId: cat('飲食'),
      date: DateTime(2026, 12, 1),
      note: '午餐',
    );
    await dao.addTransfer(
      amount: 200,
      fromAccountId: 1,
      toAccountId: 2,
      date: DateTime(2026, 12, 1),
      note: '存回',
    );
  }

  group('帳戶明細的計算', () {
    test('每一筆之後的餘額；轉出是負的、轉入是正的', () async {
      await seed();
      final bank = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(2))).getSingle();
      final entries = await db.transactionsDao.watchAccountDetails(2).first;
      final ledger = buildLedger(bank, entries);
      expect([for (final r in ledger) r.change], [52000, -3000, -500, 200]);
      expect(
        [for (final r in ledger) r.balanceAfter],
        [62000, 59000, 58500, 58700],
      );

      final dec = summarize(bank, ledger, month: DateTime(2026, 12));
      expect(
        (dec.inflow, dec.outflow, dec.startBalance, dec.endBalance),
        (200, 500, 59000, 58700),
      );
      expect(dec.rows, hasLength(2));
      final nov = summarize(bank, ledger, month: DateTime(2026, 11));
      expect((nov.inflow, nov.outflow, nov.endBalance), (52000, 3000, 59000));
      final oct = summarize(bank, ledger, month: DateTime(2026, 10));
      expect(oct.rows, isEmpty);
      expect(oct.endBalance, 10000);
      final all = summarize(bank, ledger);
      expect(
        (all.inflow, all.outflow, all.startBalance, all.endBalance),
        (52200, 3500, 10000, 58700),
      );
    });

    test('外幣帳戶收到的轉帳用轉入金額', () async {
      final yen = await db.accountsDao.createAccount(
        name: '日圓',
        currency: 'JPY',
        exchangeRate: 0.2,
      );
      await db.transactionsDao.addTransfer(
        amount: 2000,
        fromAccountId: 2,
        toAccountId: yen,
        toAmount: 950050,
        date: DateTime(2026, 11, 1),
      );
      final account = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(yen))).getSingle();
      final ledger = buildLedger(
        account,
        await db.transactionsDao.watchAccountDetails(yen).first,
      );
      expect(ledger.single.change, 950050);
    });
  });

  Future<void> openBank(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '帳戶'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '帳戶'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, '銀行'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(ListTile, '銀行'));
    await pumpUntilFound(tester, find.byType(AccountDetailPage));
    await pumpUntilSettled(tester);
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('點帳戶看明細：本月、上個月、全部紀錄', (tester) async {
    await runDb(tester, seed);
    await openBank(tester);

    expect(text(tester, 'ledger-balance'), r'$58,700');
    expect(find.text('2026年12月'), findsOneWidget);
    expect(text(tester, 'ledger-inflow'), r'+$200');
    expect(text(tester, 'ledger-outflow'), r'-$500');
    expect(text(tester, 'ledger-end'), r'$58,700');
    expect(find.text(r'餘額 $58,700'), findsOneWidget);
    expect(find.text(r'餘額 $58,500'), findsOneWidget);
    expect(find.text(r'+$200'), findsWidgets);
    // 新的在前：同一天後記的「存回」在上面。
    expect(
      tester.getTopLeft(find.text(r'餘額 $58,700')).dy,
      lessThan(tester.getTopLeft(find.text(r'餘額 $58,500')).dy),
    );

    await tester.tap(find.byTooltip('上個月'));
    await pumpUntilSettled(tester);
    expect(find.text('2026年11月'), findsOneWidget);
    expect(text(tester, 'ledger-inflow'), r'+$52,000');
    expect(text(tester, 'ledger-end'), r'$59,000');
    expect(find.text(r'餘額 $59,000'), findsOneWidget);

    await tester.tap(find.byTooltip('上個月'));
    await pumpUntilSettled(tester);
    expect(find.text('這個月沒有紀錄'), findsOneWidget);

    await tester.tap(find.text('全部紀錄'));
    await pumpUntilSettled(tester);
    expect(find.text('2026年10月'), findsNothing);
    expect(text(tester, 'ledger-start'), r'$10,000');
    expect(text(tester, 'ledger-inflow'), r'+$52,200');
    expect(find.text(r'餘額 $62,000'), findsOneWidget);
    // 今年的日期不加年份。
    expect(find.text('11月5日 星期四'), findsOneWidget);

    // 點紀錄可以修改。
    await tester.tap(find.text(r'餘額 $62,000'));
    await pumpUntilFound(tester, find.byType(TransactionFormPage));
  });

  testWidgets('隱藏金額時，餘額顯示成 ＊＊＊＊', (tester) async {
    await runDb(tester, seed);
    await openBank(tester);
    await tester.tap(find.byType(BackButton));
    await pumpUntilSettled(tester);
    await tester.tap(find.byTooltip('隱藏金額'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(ListTile, '銀行'));
    await pumpUntilFound(tester, find.byType(AccountDetailPage));
    await pumpUntilSettled(tester);
    expect(text(tester, 'ledger-balance'), '＊＊＊＊');
    expect(find.text('餘額 ＊＊＊＊'), findsNWidgets(2));
    expect(text(tester, 'ledger-outflow'), r'-$500', reason: '收支本身不隱藏');
  });

  testWidgets('帳戶表單：新增、移除帳號末碼', (tester) async {
    await openBank(tester);
    await tester.tap(find.byKey(const Key('edit-account')));
    await pumpUntilFound(tester, find.text('編輯帳戶'));
    await pumpUntilSettled(tester);

    Future<void> addAlias(String alias) async {
      await tester.ensureVisible(find.byKey(const Key('add-alias')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('add-alias')));
      await pumpUntilFound(tester, find.byKey(const Key('alias-input')));
      await tester.enterText(find.byKey(const Key('alias-input')), alias);
      await tester.tap(find.widgetWithText(TextButton, '新增'));
      await pumpUntilSettled(tester);
    }

    await addAlias(' 1234 ');
    await addAlias('822-****1234');
    await tester.tap(find.byTooltip('移除「822-****1234」'));
    await pumpUntilSettled(tester);
    await scrollToAndTap(
      tester,
      find.widgetWithText(FilledButton, '儲存'),
      page: find.byType(ListView).last,
    );
    await pumpUntilFound(tester, find.text('已更新帳戶'));
    expect(await runDb(tester, () => db.accountAliasesDao.forAccount(2)), [
      '1234',
    ]);

    // 再打開：載入已經存的末碼。
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('edit-account')));
    await pumpUntilFound(tester, find.text('編輯帳戶'));
    await pumpUntilSettled(tester);
    expect(find.widgetWithText(InputChip, '1234'), findsOneWidget);
  });

  test('別名：同一個帳號只能對應一個地方；記住「不是我的帳戶」', () async {
    final aliases = db.accountAliasesDao;
    await aliases.setForAccount(1, ['1234', '1234', ' ', '現金袋']);
    expect(await aliases.forAccount(1), ['1234', '現金袋']);
    await aliases.setForAccount(2, ['1234']);
    expect(await aliases.forAccount(1), ['現金袋']);
    expect(await aliases.forAccount(2), ['1234']);
    await aliases.remember('房東', null);
    await aliases.remember('房東', 2);
    expect(await aliases.forAccount(2), ['1234', '房東']);
    await aliases.forget('房東');
    expect(await aliases.forAccount(2), ['1234']);
  });

  testWidgets('不是今年的紀錄，日期加上年份', (tester) async {
    await runDb(tester, () async {
      await seed();
      final cats = await db.select(db.categories).get();
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 2,
        categoryId: cats.firstWhere((c) => c.name == '飲食').id,
        date: DateTime(2025, 12, 31),
      );
    });
    await openBank(tester);
    await tester.tap(find.text('全部紀錄'));
    await pumpUntilSettled(tester);
    await tester.scrollUntilVisible(
      find.text('2025年12月31日 星期三'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('2025年12月31日 星期三'), findsOneWidget);
    expect(find.text('12月1日 星期二'), findsOneWidget);
  });
}
