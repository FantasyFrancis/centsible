import 'package:centsible/data/database.dart';
import 'package:centsible/features/accounts/account_form_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;

  void expectText(WidgetTester tester, String key, String text) {
    expect(tester.widget<Text>(find.byKey(Key(key))).data, text);
  }

  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  /// 打開 App，切到帳戶頁，等帳戶清單載入。
  Future<void> openAccountsTab(WidgetTester tester) async {
    await pumpApp(tester, db);
    await tester.tap(find.widgetWithText(NavigationDestination, '帳戶'));
    await pumpUntilFound(tester, find.text('淨資產'));
    await pumpUntilSettled(tester);
  }

  Future<void> openNewAccountForm(WidgetTester tester) async {
    await tester.tap(find.byTooltip('新增帳戶'));
    await pumpUntilFound(tester, find.byKey(const Key('account-name')));
    await pumpUntilSettled(tester);
  }

  Future<void> openEditAccountForm(WidgetTester tester, String name) async {
    // 點帳戶先進帳戶明細（階段 16），再按右上角的編輯。
    await tester.tap(find.widgetWithText(ListTile, name));
    await pumpUntilFound(tester, find.byKey(const Key('edit-account')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('edit-account')));
    await pumpUntilFound(tester, find.text('編輯帳戶'));
    await pumpUntilSettled(tester);
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await pumpUntilSettled(tester);
    await tester.tap(find.text(label));
  }

  Future<void> waitFormClosed(WidgetTester tester) async {
    await pumpUntilGone(tester, find.byType(AccountFormPage));
    await pumpUntilSettled(tester);
    // 從帳戶明細開的表單：關閉後回到明細頁（刪除帳戶時明細頁自己會關），再回帳戶頁。
    if (find.byKey(const Key('edit-account')).evaluate().isNotEmpty) {
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
    }
  }

  testWidgets('新增帳戶後出現在清單，總資產也更新', (tester) async {
    await openAccountsTab(tester);
    await openNewAccountForm(tester);

    await tester.enterText(find.byKey(const Key('account-name')), '悠遊卡');
    await tester.tap(find.widgetWithText(ChoiceChip, '其他'));
    await tester.enterText(find.byKey(const Key('initial-balance')), '500');
    await tapButton(tester, '儲存');

    await waitFormClosed(tester);
    expect(find.text('已新增帳戶'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '悠遊卡'), findsOneWidget);
    // 悠遊卡 $500：淨資產、資產都是 $500。
    expectText(tester, 'net-worth', '\$500');
    expectText(tester, 'assets', '資產 \$500');
  });

  testWidgets('信用卡輸入負的期初餘額，餘額和總資產顯示負數', (tester) async {
    await openAccountsTab(tester);
    await openNewAccountForm(tester);

    await tester.enterText(find.byKey(const Key('account-name')), '乙銀信用卡');
    await tester.tap(find.widgetWithText(ChoiceChip, '信用卡'));
    await tester.pump();
    expect(find.textContaining('負債請輸入負數'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('initial-balance')), '-5000');
    await tapButton(tester, '儲存');

    await waitFormClosed(tester);
    expectText(tester, 'net-worth', '-\$5,000');
    expectText(tester, 'liabilities', '負債 -\$5,000');
    final card = (await runDb(
      tester,
      () => db.accountsDao.watchBalances().first,
    )).firstWhere((a) => a.account.name == '乙銀信用卡').account;
    expect(card.type, AccountType.credit);
  });

  testWidgets('修改現金的期初餘額，總資產跟著變', (tester) async {
    await openAccountsTab(tester);
    await openEditAccountForm(tester, '現金');

    await tester.enterText(find.byKey(const Key('initial-balance')), '1000');
    await tapButton(tester, '儲存');

    await waitFormClosed(tester);
    expect(find.text('已更新帳戶'), findsOneWidget);
    expectText(tester, 'net-worth', '\$1,000');
  });

  testWidgets('名稱重複時顯示錯誤，停留在表單', (tester) async {
    await openAccountsTab(tester);
    await openNewAccountForm(tester);

    await tester.enterText(find.byKey(const Key('account-name')), '銀行');
    await tapButton(tester, '儲存');

    await pumpUntilFound(tester, find.text('已經有叫「銀行」的帳戶'));
    expect(find.byType(AccountFormPage), findsOneWidget);
  });

  testWidgets('封存帳戶後移到「已封存」區塊', (tester) async {
    await openAccountsTab(tester);
    await openEditAccountForm(tester, '銀行');

    await tapButton(tester, '封存帳戶');
    await waitFormClosed(tester);

    expect(find.text('已封存帳戶'), findsOneWidget);
    expect(find.text('已封存（1）'), findsOneWidget);
    // ExpansionTile 預設收合，裡面的帳戶看不到。
    expect(find.widgetWithText(ListTile, '銀行'), findsNothing);
    await tester.tap(find.text('已封存（1）'));
    await pumpUntilSettled(tester);
    expect(find.widgetWithText(ListTile, '銀行'), findsOneWidget);
  });

  testWidgets('不能封存最後一個使用中的帳戶', (tester) async {
    final bank = (await runDb(
      tester,
      () => db.accountsDao.watchBalances().first,
    )).last.account;
    await runDb(tester, () => db.accountsDao.setArchived(bank.id, true));

    await openAccountsTab(tester);
    await openEditAccountForm(tester, '現金');
    await tapButton(tester, '封存帳戶');

    await pumpUntilFound(tester, find.text('至少要保留一個使用中的帳戶'));
    expect(find.byType(AccountFormPage), findsOneWidget);
  });

  testWidgets('有紀錄的帳戶不能刪除；沒有紀錄的可以', (tester) async {
    final food = (await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    )).first.id;
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1, // 現金
        categoryId: food,
        date: testToday,
      ),
    );
    await openAccountsTab(tester);

    // 現金有紀錄：刪除失敗
    await openEditAccountForm(tester, '現金');
    await tester.tap(find.byTooltip('刪除帳戶'));
    await pumpUntilFound(tester, find.text('刪除「現金」？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await pumpUntilFound(tester, find.text('這個帳戶已有紀錄，只能封存，不能刪除'));
    // tester.pageBack() 找的是 flutter/material 的返回按鈕，
    // 但這個 App 用的是 material_ui 套件的 BackButton（Flutter 3.50 起是不同的類別），
    // 所以直接找 BackButton 來點。
    await tester.tap(find.byType(BackButton));
    await waitFormClosed(tester);

    // 銀行沒有紀錄：刪除成功
    await openEditAccountForm(tester, '銀行');
    await tester.tap(find.byTooltip('刪除帳戶'));
    await pumpUntilFound(tester, find.text('刪除「銀行」？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await waitFormClosed(tester);
    expect(find.text('已刪除帳戶'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '銀行'), findsNothing);
  });

  testWidgets('轉帳按鈕直接打開轉帳表單', (tester) async {
    await openAccountsTab(tester);
    await tester.tap(find.byTooltip('轉帳'));
    await pumpUntilFound(tester, find.text('轉出帳戶'));
    expect(find.text('轉入帳戶'), findsOneWidget);
  });
}
