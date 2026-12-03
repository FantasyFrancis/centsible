import 'package:centsible/data/database.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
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

  /// 打開新增表單，等表單載入完成。
  Future<void> openNewForm(WidgetTester tester) async {
    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
  }

  /// 點列表上的一筆紀錄，等編輯表單載入、換頁動畫播完。
  Future<void> openEditForm(WidgetTester tester, String title) async {
    await tester.tap(find.text(title));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
  }

  /// 按下儲存或刪除後，等表單頁關閉、離場動畫播完。
  Future<void> waitFormClosed(WidgetTester tester) async {
    await pumpUntilGone(tester, find.byType(TransactionFormPage));
    await pumpUntilSettled(tester);
  }

  Future<void> tapSave(WidgetTester tester) => scrollToAndTap(
    tester,
    find.text('儲存'),
    page: find.byType(TransactionFormPage),
  );

  testWidgets('沒有紀錄時顯示空狀態與本月標題', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    expect(find.text('2026年12月'), findsOneWidget);
  });

  testWidgets('新增一筆支出，列表與月摘要都會更新', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    await openNewForm(tester);
    await tester.enterText(find.byKey(const Key('amount')), '120');
    await tester.tap(find.widgetWithText(ChoiceChip, '飲食'));
    await tester.enterText(find.widgetWithText(TextFormField, '備註（選填）'), '午餐');
    await tester.pump();
    await tapSave(tester);

    await waitFormClosed(tester);
    expect(find.text('已新增'), findsOneWidget);
    expect(find.text('午餐・現金'), findsOneWidget);
    expect(find.text('飲食'), findsOneWidget);
    expect(find.text('12月2日 星期三'), findsOneWidget);
    // 紀錄本身、當天小計、月摘要的結餘（0 − 120），共三個 -$120。
    expect(find.text('-\$120'), findsNWidgets(3));

    final saved = await runDb(
      tester,
      () => db.transactionsDao.watchMonth(2026, 12).first,
    );
    expect(saved.single.amount, 120);
    expect(saved.single.occurredOn, '2026-12-02');
  });

  testWidgets('新增轉帳：預設從現金轉到銀行，不算進收支', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    await openNewForm(tester);
    await tester.tap(find.text('轉帳'));
    await tester.pump();
    expect(find.text('轉出帳戶'), findsOneWidget);
    expect(find.text('轉入帳戶'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('amount')), '3000');
    await tapSave(tester);

    await waitFormClosed(tester);
    expect(find.text('現金 → 銀行'), findsOneWidget);
    expect(find.text('\$3,000'), findsOneWidget);
    // 月摘要的收入、支出都還是 0。
    expect(find.text('\$0'), findsNWidgets(3));
  });

  testWidgets('沒填金額不能儲存', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    await openNewForm(tester);
    await tapSave(tester);
    await tester.pump();

    expect(find.text('請輸入金額'), findsOneWidget);
    expect(find.text('新增紀錄'), findsOneWidget); // 還停在表單
  });

  testWidgets('點一筆紀錄可以修改金額', (tester) async {
    final food = await categoryId(tester, '飲食');
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food,
        date: testToday,
      ),
    );
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('飲食'));

    await openEditForm(tester, '飲食');
    expect(find.text('編輯紀錄'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '120'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('amount')), '150');
    await tapSave(tester);

    await waitFormClosed(tester);
    expect(find.text('已更新'), findsOneWidget);
    expect(find.text('-\$150'), findsWidgets);
    expect(find.text('-\$120'), findsNothing);
  });

  testWidgets('刪除紀錄前會確認，刪除後回到空狀態', (tester) async {
    final food = await categoryId(tester, '飲食');
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food,
        date: testToday,
      ),
    );
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('飲食'));

    await openEditForm(tester, '飲食');
    await tester.tap(find.byTooltip('刪除'));
    await pumpUntilFound(tester, find.text('刪除這筆紀錄？'));
    await pumpUntilSettled(tester);

    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await waitFormClosed(tester);
    expect(find.text('已刪除'), findsOneWidget);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));
  });

  testWidgets('切換到上個月，顯示上個月的紀錄', (tester) async {
    final food = await categoryId(tester, '飲食');
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 999,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 11, 15),
      ),
    );
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    await tester.tap(find.byTooltip('上個月'));
    await pumpUntilFound(tester, find.text('2026年11月'));
    await pumpUntilFound(tester, find.text('11月15日 星期日'));

    // 點月份標題回到本月。
    await tester.tap(find.text('2026年11月'));
    await pumpUntilFound(tester, find.text('2026年12月'));
  });
}
