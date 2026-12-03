// 階段 10：帳戶頁的群組、隱藏金額、排列方式、外幣帳戶，以及群組管理。
import 'package:centsible/data/database.dart';
import 'package:centsible/features/accounts/account_view_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  Future<void> openAccountsTab(
    WidgetTester tester, {
    MemoryAccountViewStore? store,
  }) async {
    await pumpApp(tester, db, accountView: store);
    await tester.tap(find.widgetWithText(NavigationDestination, '帳戶'));
    await pumpUntilFound(tester, find.text('淨資產'));
    await pumpUntilSettled(tester);
  }

  Future<void> addAccounts(WidgetTester tester) => runDb(tester, () async {
    final dao = db.accountsDao;
    await dao.updateAccount(1, initialBalance: 1000); // 現金
    await dao.createAccount(
      name: '日幣帳戶',
      currency: 'JPY',
      exchangeRate: 0.2,
      initialBalance: 1000000, // ¥10,000 ≈ $2,000
    );
    await dao.createAccount(
      name: '朋友的錢',
      initialBalance: 5000,
      includeInTotal: false,
    );
    await dao.createAccount(
      name: '甲銀信用卡',
      type: AccountType.credit,
      initialBalance: -300,
    );
  });

  testWidgets('依群組顯示、群組小計；外幣顯示原幣和約多少台幣；不計入總資產的不算', (tester) async {
    await addAccounts(tester);
    await openAccountsTab(tester);

    expect(textOf(tester, 'net-worth'), '\$2,700');
    expect(textOf(tester, 'assets'), '資產 \$3,000');
    expect(textOf(tester, 'liabilities'), '負債 -\$300');

    for (final name in ['現金', '銀行', '信用卡', '其他']) {
      expect(find.byKey(ValueKey('group-$name')), findsOneWidget);
    }
    // 「其他」群組：日幣 $2,000，朋友的錢不計入。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('group-其他')),
        matching: find.text('\$2,000'),
      ),
      findsOneWidget,
    );
    expect(find.text('¥10,000'), findsOneWidget);
    expect(find.text('約 \$2,000'), findsOneWidget);
    expect(find.text('1 JPY = 0.2 台幣'), findsOneWidget);
    expect(find.text('不計入總資產'), findsOneWidget);
  });

  testWidgets('點群組標題收合、再點展開', (tester) async {
    await addAccounts(tester);
    await openAccountsTab(tester);

    expect(find.widgetWithText(ListTile, '甲銀信用卡'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-信用卡')));
    await tester.pump();
    expect(find.widgetWithText(ListTile, '甲銀信用卡'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('group-信用卡')));
    await tester.pump();
    expect(find.widgetWithText(ListTile, '甲銀信用卡'), findsOneWidget);
  });

  testWidgets('眼睛按鈕隱藏所有金額，設定會記住', (tester) async {
    await addAccounts(tester);
    final store = MemoryAccountViewStore();
    await openAccountsTab(tester, store: store);

    await tester.tap(find.byTooltip('隱藏金額'));
    await tester.pump();
    expect(textOf(tester, 'net-worth'), hiddenAmount);
    expect(find.text('¥10,000'), findsNothing);
    expect(find.text('約 \$2,000'), findsNothing);
    expect(store.value.hideAmounts, isTrue);

    await tester.tap(find.byTooltip('顯示金額'));
    await tester.pump();
    expect(textOf(tester, 'net-worth'), '\$2,700');
  });

  testWidgets('排列方式：依餘額（群組內）', (tester) async {
    await runDb(tester, () async {
      await db.accountsDao.createAccount(name: '小錢', initialBalance: 10);
      await db.accountsDao.createAccount(name: '大錢', initialBalance: 900);
    });
    final store = MemoryAccountViewStore();
    await openAccountsTab(tester, store: store);

    double y(String name) =>
        tester.getTopLeft(find.widgetWithText(ListTile, name)).dy;
    expect(y('小錢'), lessThan(y('大錢')));

    await tester.tap(find.byTooltip('排列方式與群組'));
    await pumpUntilFound(tester, find.text('依餘額（由大到小）'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('依餘額（由大到小）'));
    await pumpUntilSettled(tester);
    expect(y('大錢'), lessThan(y('小錢')));
    expect(store.value.sort, AccountSort.balance);
  });

  testWidgets('管理群組：新增「電子支付」，之後新增帳戶可以選', (tester) async {
    await openAccountsTab(tester);
    await tester.tap(find.byTooltip('排列方式與群組'));
    await pumpUntilFound(tester, find.text('管理群組'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('管理群組'));
    await pumpUntilFound(tester, find.text('帳戶群組'));
    await pumpUntilSettled(tester);

    await tester.tap(find.byTooltip('新增群組'));
    await pumpUntilFound(tester, find.byKey(const Key('group-name')));
    await pumpUntilSettled(tester);
    await tester.enterText(find.byKey(const Key('group-name')), '電子支付');
    await tester.tap(find.byKey(const ValueKey('group-icon-epay')));
    await tester.tap(find.widgetWithText(TextButton, '儲存'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, '電子支付'));
    await pumpUntilSettled(tester);
    expect(find.text('0 個帳戶'), findsWidgets);

    // 同名：顯示錯誤
    await tester.tap(find.byTooltip('新增群組'));
    await pumpUntilFound(tester, find.byKey(const Key('group-name')));
    await pumpUntilSettled(tester);
    await tester.enterText(find.byKey(const Key('group-name')), '電子支付');
    await tester.tap(find.widgetWithText(TextButton, '儲存'));
    await pumpUntilFound(tester, find.text('已經有叫「電子支付」的群組'));
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await pumpUntilSettled(tester);

    // 有帳戶的群組不能刪
    await tester.tap(find.widgetWithText(ListTile, '現金'));
    await pumpUntilFound(tester, find.text('刪除'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('刪除'));
    await pumpUntilFound(tester, find.text('這個群組裡還有帳戶，請先把帳戶移到別的群組'));

    final groups = await runDb(tester, () => db.accountGroupsDao.all());
    final epay = groups.firstWhere((g) => g.name == '電子支付');
    expect(epay.icon, 'epay');
    expect(epay.sortOrder, groups.length - 1);
  });

  testWidgets('新增外幣帳戶：選群組、幣別、填匯率、不計入總資產', (tester) async {
    await openAccountsTab(tester);
    await tester.tap(find.byTooltip('新增帳戶'));
    await pumpUntilFound(tester, find.byKey(const Key('account-name')));
    await pumpUntilSettled(tester);

    await tester.enterText(find.byKey(const Key('account-name')), '美金帳戶');
    await tester.tap(find.widgetWithText(ChoiceChip, '銀行'));
    await tester.tap(find.byKey(const Key('account-currency')));
    await pumpUntilFound(tester, find.text('美金（USD）'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('美金（USD）').last);
    await pumpUntilSettled(tester);

    expect(find.byKey(const Key('exchange-rate')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('exchange-rate')), '32');
    await tester.enterText(find.byKey(const Key('initial-balance')), '100.5');
    await tester.ensureVisible(find.byKey(const Key('include-in-total')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('include-in-total')));
    await tester.pump();
    await tester.ensureVisible(find.text('儲存'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('儲存'));
    await pumpUntilFound(tester, find.text('已新增帳戶'));
    await pumpUntilSettled(tester);

    expect(find.text('US\$100.50'), findsOneWidget);
    expect(find.text('約 \$3,216'), findsOneWidget);
    expect(textOf(tester, 'net-worth'), '\$0');

    final account = (await runDb(
      tester,
      () => db.accountsDao.watchBalances().first,
    )).firstWhere((a) => a.account.name == '美金帳戶').account;
    expect(account.currency, 'USD');
    expect(account.initialBalance, 10050);
    expect(account.exchangeRate, 32);
    expect(account.includeInTotal, isFalse);
    expect(account.type, AccountType.bank);
  });

  testWidgets('有紀錄的帳戶：幣別不能改', (tester) async {
    await runDb(tester, () async {
      final food =
          (await db.categoriesDao.watchByType(CategoryType.expense).first)
              .first
              .id;
      await db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food,
        date: testToday,
      );
    });
    await openAccountsTab(tester);
    await tester.tap(find.widgetWithText(ListTile, '現金'));
    await pumpUntilFound(tester, find.byKey(const Key('edit-account')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('edit-account')));
    await pumpUntilFound(tester, find.text('已有紀錄或固定收支的帳戶不能改幣別'));
  });

  testWidgets('不同幣別的帳戶之間轉帳：要填轉入金額', (tester) async {
    await runDb(
      tester,
      () => db.accountsDao.createAccount(
        name: '日幣帳戶',
        currency: 'JPY',
        exchangeRate: 0.2,
      ),
    );
    await openAccountsTab(tester);
    await tester.tap(find.byTooltip('轉帳'));
    await pumpUntilFound(tester, find.text('轉入帳戶'));
    await pumpUntilSettled(tester);
    expect(find.byKey(const Key('to-amount')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('to-account')));
    await pumpUntilFound(tester, find.text('日幣帳戶（JPY）'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('日幣帳戶（JPY）').last);
    await pumpUntilSettled(tester);

    expect(find.byKey(const Key('to-amount')), findsOneWidget);
    expect(find.text('轉出金額'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('amount')), '2000');
    await scrollToAndTap(
      tester,
      find.text('儲存'),
      page: find.byType(Scaffold).last,
    );
    await tester.pump();
    expect(find.text('請輸入金額'), findsOneWidget); // 轉入金額沒填

    await tester.enterText(find.byKey(const Key('to-amount')), '9500.5');
    await scrollToAndTap(
      tester,
      find.text('儲存'),
      page: find.byType(Scaffold).last,
    );
    await pumpUntilFound(tester, find.text('¥9,500.50'));

    final entry = (await runDb(
      tester,
      () => db.transactionsDao.allDetails(),
    )).single.entry;
    expect(entry.amount, 2000);
    expect(entry.toAmount, 950050);
  });
}
