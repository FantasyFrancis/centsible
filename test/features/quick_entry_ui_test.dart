// 階段 19：新增紀錄畫面改版（計算機鍵盤、今天／昨天／前天、常用分類、
// 依分類記住帳戶、備註建議、儲存再記一筆、常用範本）。
import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
import 'package:centsible/features/templates/templates_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<int> categoryId(WidgetTester tester, String name) async {
    final list = await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    );
    return list.firstWhere((c) => c.name == name).id;
  }

  Future<int> accountId(WidgetTester tester, String name) async {
    final list = await runDb(
      tester,
      () => db.accountsDao.watchBalances().first,
    );
    return list.firstWhere((a) => a.account.name == name).account.id;
  }

  /// 「復原」在背景刪除紀錄，給資料庫一點真實時間。
  Future<void> waitDb(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  Future<List<TransactionDetails>> entries(WidgetTester tester) =>
      runDb(tester, () => db.transactionsDao.allDetails());

  Future<void> openNewForm(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byTooltip('新增紀錄'));
    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
  }

  Future<void> tapKeys(WidgetTester tester, String keys) async {
    for (final k in keys.split(' ')) {
      await tester.tap(find.byKey(Key('key-$k')));
      await tester.pump();
    }
  }

  String amountText(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('amount')),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  Future<void> saveAndClose(WidgetTester tester) async {
    await tester.tap(find.text('儲存'));
    await pumpUntilGone(tester, find.byType(TransactionFormPage));
    await pumpUntilSettled(tester);
  }

  group('計算機鍵盤', () {
    testWidgets('打開就有鍵盤；120+35 顯示 = \$155，存成 155', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '1 2 0 加 3 5');
      expect(amountText(tester), '120+35');
      expect(find.text('= \$155'), findsOneWidget);
      await saveAndClose(tester);
      expect((await entries(tester)).single.entry.amount, 155);
    });

    testWidgets('連按兩個符號會換掉前一個；開頭不能是符號；刪除', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '加 5 加 乘');
      expect(amountText(tester), '5×');
      await tapKeys(tester, '00 backspace');
      expect(amountText(tester), '5×0');
      await tester.longPress(find.byKey(const Key('key-backspace')));
      await tester.pump();
      expect(amountText(tester), '');
    });

    testWidgets('算式不完整、除以 0 時顯示原因，不會存', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '5 除 0');
      await tester.tap(find.text('儲存'));
      await tester.pump();
      expect(find.text('不能除以 0'), findsOneWidget);
      expect(find.byType(TransactionFormPage), findsOneWidget);
    });

    testWidgets('括號：(120+35)×2 = \$310；右括號只在有左括號時才打得出來', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, 'close open 1 2 0 加 3 5 close close 乘 2');
      expect(amountText(tester), '(120+35)×2');
      expect(find.text('= \$310'), findsOneWidget);
      await saveAndClose(tester);
      expect((await entries(tester)).single.entry.amount, 310);
    });

    testWidgets('括號前後自動補 ×', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '2 open 3 close 4');
      expect(amountText(tester), '2×(3)×4');
    });

    testWidgets('=：先算出結果，按符號接著算，按數字重新開始', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '1 2 0 加 3 5 equals');
      expect(amountText(tester), '155');
      await tapKeys(tester, '乘 2 equals');
      expect(amountText(tester), '310');
      await tapKeys(tester, '5');
      expect(amountText(tester), '5');
      await tapKeys(tester, 'equals open 1 加 1 close equals');
      expect(amountText(tester), '2');
    });

    testWidgets('=：台幣按了就捨入到元，接著算用捨入後的數字', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '1 0 0 0 除 3 equals');
      expect(amountText(tester), '333');
      await tapKeys(tester, '乘 3 equals');
      expect(amountText(tester), '999');
    });

    testWidgets('=：中間結果可以是負的，存的時候要大於 0', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '1 0 0 減 1 5 0 equals');
      expect(amountText(tester), '−50');
      await tester.tap(find.text('儲存'));
      await tester.pump();
      expect(find.text('金額必須大於 0'), findsOneWidget);
      await tapKeys(tester, '加 8 0 equals');
      expect(amountText(tester), '30');
    });

    testWidgets('括號沒有配對：按 = 顯示原因，再按別的鍵就清掉；不能存', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, 'open 1 2 0 加 3 5 equals');
      expect(amountText(tester), '(120+35');
      expect(find.text('括號沒有配對'), findsOneWidget);
      await tapKeys(tester, '1');
      expect(find.text('括號沒有配對'), findsNothing);
      await tester.tap(find.text('儲存'));
      await tester.pump();
      expect(find.text('括號沒有配對'), findsOneWidget);
      expect(find.byType(TransactionFormPage), findsOneWidget);
      // 按儲存出現的紅字：補上右括號，紅字馬上不見（1.4.1 的問題）。
      await tapKeys(tester, 'close');
      await tester.pump();
      expect(amountText(tester), '(120+351)');
      expect(find.text('括號沒有配對'), findsNothing);
      expect(find.text('= \$471'), findsOneWidget);
    });

    testWidgets('儲存時的紅字：還沒改好就換成現在的原因', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, 'open 5 加');
      await tester.tap(find.text('儲存'));
      await tester.pump();
      expect(find.text('括號沒有配對'), findsOneWidget);
      await tapKeys(tester, 'close');
      await tester.pump();
      // 「(5+」後面不能直接關括號，按了沒反應，紅字還在。
      expect(find.text('括號沒有配對'), findsOneWidget);
      await tapKeys(tester, '3 close');
      await tester.pump();
      expect(find.text('括號沒有配對'), findsNothing);
      await saveAndClose(tester);
      expect((await entries(tester)).single.entry.amount, 8);
    });

    testWidgets('收起鍵盤時把算式換成結果', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '8 5 乘 2');
      await tester.tap(find.byTooltip('收起鍵盤'));
      await pumpUntilSettled(tester);
      expect(find.byKey(const Key('key-1')), findsNothing);
      expect(amountText(tester), '170');
    });
  });

  testWidgets('點「昨天」記在昨天', (tester) async {
    await openNewForm(tester);
    await tapKeys(tester, '6 0');
    await tapVisible(tester, find.byKey(const Key('date-1')));
    await tester.pump();
    expect(find.text('12月1日 星期二'), findsOneWidget);
    await saveAndClose(tester);
    expect((await entries(tester)).single.entry.occurredOn, '2026-12-01');
  });

  testWidgets('儲存，再記一筆：存好不關閉，清掉金額和備註，可以復原', (tester) async {
    await openNewForm(tester);
    await tapKeys(tester, '6 0');
    await tester.enterText(find.byKey(const Key('note')), '早餐');
    await tester.tap(find.byKey(const Key('save-next')));
    await pumpUntilFound(tester, find.textContaining('已記下 \$60'));
    expect(find.byType(TransactionFormPage), findsOneWidget);
    expect(amountText(tester), '');
    expect(await entries(tester), hasLength(1));

    await pumpUntilSettled(tester);
    await tester.tap(find.text('復原'));
    await waitDb(tester);
    expect(await entries(tester), isEmpty);
  });

  testWidgets('選了分類就換成這個分類上次用的帳戶；自己選過就不再換', (tester) async {
    final shopping = await categoryId(tester, '購物');
    final bank = await accountId(tester, '銀行');
    await runDb(
      tester,
      () => db.transactionsDao.addEntry(
        type: TransactionType.expense,
        amount: 500,
        accountId: bank,
        categoryId: shopping,
        date: DateTime(2026, 11, 20),
      ),
    );
    await openNewForm(tester);
    await tapVisible(tester, categoryButton('購物'));
    await pumpUntilSettled(tester);
    expect(
      find.descendant(
        of: find.byType(DropdownButtonFormField<int>),
        matching: find.text('銀行'),
      ),
      findsOneWidget,
    );
    await tapKeys(tester, '9 9');
    await saveAndClose(tester);
    final saved = (await entries(tester)).last.entry;
    expect(saved.accountId, bank);
  });

  testWidgets('備註建議：點了就填入', (tester) async {
    final food = await categoryId(tester, '飲食');
    final cash = await accountId(tester, '現金');
    for (final note in ['便當', '便當', '便利商店']) {
      await runDb(
        tester,
        () => db.transactionsDao.addEntry(
          type: TransactionType.expense,
          amount: 90,
          accountId: cash,
          categoryId: food,
          date: DateTime(2026, 11, 20),
          note: note,
        ),
      );
    }
    await openNewForm(tester);
    await tapVisible(tester, categoryButton('飲食'));
    await tapVisible(tester, find.byKey(const Key('note')));
    await tester.enterText(find.byKey(const Key('note')), '便');
    await pumpUntilFound(tester, find.byKey(const Key('note-suggestions')));
    final chips = find.descendant(
      of: find.byKey(const Key('note-suggestions')),
      matching: find.byType(ActionChip),
    );
    expect(chips, findsNWidgets(2));
    await tester.tap(find.widgetWithText(ActionChip, '便當'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('note')),
        matching: find.text('便當'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('分類很多時先顯示常用的，「全部」展開', (tester) async {
    await openNewForm(tester);
    // 預設 12 個支出分類，先顯示 9 個加「全部」。
    expect(categoryButton('金融&保險'), findsNothing);
    await tapVisible(tester, find.byKey(const Key('category-more')));
    await pumpUntilSettled(tester);
    expect(categoryButton('金融&保險'), findsOneWidget);
    expect(find.text('收合'), findsOneWidget);
  });

  group('常用範本', () {
    testWidgets('存成範本 → 下次點一下就記好並關閉，可以復原', (tester) async {
      await openNewForm(tester);
      await tapKeys(tester, '6 0');
      await tester.enterText(find.byKey(const Key('note')), '蛋餅');
      await tapVisible(tester, find.byKey(const Key('save-template')));
      await pumpUntilFound(tester, find.byKey(const Key('template-name')));
      await pumpUntilSettled(tester);
      // 名稱預設是備註。
      expect(find.widgetWithText(TextField, '蛋餅'), findsWidgets);
      await tester.enterText(find.byKey(const Key('template-name')), '早餐');
      await tester.tap(find.text('存起來'));
      await pumpUntilFound(tester, find.textContaining('已存成常用範本「早餐」'));
      // 存範本不會記帳，表單還開著。
      expect(await entries(tester), isEmpty);
      expect(find.byType(TransactionFormPage), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await pumpUntilGone(tester, find.byType(TransactionFormPage));
      await pumpUntilSettled(tester);

      await tester.tap(find.byTooltip('新增紀錄'));
      await pumpUntilFound(tester, find.text('早餐 \$60'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('早餐 \$60'));
      await pumpUntilGone(tester, find.byType(TransactionFormPage));
      expect(find.text('已記下：早餐 \$60・今天'), findsOneWidget);
      final saved = (await entries(tester)).single.entry;
      expect(
        (saved.amount, saved.note, saved.occurredOn),
        (60, '蛋餅', '2026-12-02'),
      );

      await tester.tap(find.text('復原'));
      await waitDb(tester);
      expect(await entries(tester), isEmpty);
    });

    testWidgets('長按範本：帶進表單，改了再存', (tester) async {
      final food = await categoryId(tester, '飲食');
      final bank = await accountId(tester, '銀行');
      await runDb(
        tester,
        () => db.templatesDao.createTemplate(
          name: '午餐',
          type: TransactionType.expense,
          amount: 120,
          accountId: bank,
          categoryId: food,
        ),
      );
      await openNewForm(tester);
      await tester.longPress(find.text('午餐 \$120'));
      await pumpUntilSettled(tester);
      expect(amountText(tester), '120');
      expect(find.byType(TransactionFormPage), findsOneWidget);
      expect(await entries(tester), isEmpty);
      await tapVisible(tester, find.byKey(const Key('amount')));
      await tapKeys(tester, 'backspace backspace backspace 1 5 0');
      await saveAndClose(tester);
      final saved = (await entries(tester)).single.entry;
      expect((saved.amount, saved.accountId), (150, bank));
    });

    testWidgets('管理頁：改名稱和金額、刪除', (tester) async {
      final food = await categoryId(tester, '飲食');
      final cash = await accountId(tester, '現金');
      await runDb(
        tester,
        () => db.templatesDao.createTemplate(
          name: '咖啡',
          type: TransactionType.expense,
          amount: 55,
          accountId: cash,
          categoryId: food,
        ),
      );
      await pumpApp(tester, db);
      await pumpUntilSettled(tester);
      await tester.tap(find.text('更多'));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.text('常用範本'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('1 個'), findsOneWidget);
      await tester.tap(find.text('常用範本'));
      await pumpUntilFound(tester, find.byType(TemplatesPage));
      await pumpUntilSettled(tester);
      expect(find.text('支出・飲食・現金'), findsOneWidget);

      await tester.tap(find.text('咖啡'));
      await pumpUntilSettled(tester);
      await tester.enterText(find.byKey(const Key('template-edit-name')), '拿鐵');
      await tester.enterText(
        find.byKey(const Key('template-edit-amount')),
        '0',
      );
      await tester.tap(find.text('儲存'));
      await tester.pump();
      expect(find.text('請輸入大於 0 的金額'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('template-edit-amount')),
        '65',
      );
      await tester.tap(find.text('儲存'));
      await pumpUntilGone(tester, find.byType(AlertDialog));
      await pumpUntilSettled(tester);
      expect(find.text('拿鐵'), findsOneWidget);
      expect(find.text('\$65'), findsOneWidget);

      await tester.tap(find.text('拿鐵'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('刪除'));
      await pumpUntilFound(tester, find.text('還沒有常用範本'));
    });
  });
}
