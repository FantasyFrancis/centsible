// 階段 11：固定收支的畫面流程。
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/schedule.dart';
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

  Future<int> food(WidgetTester tester) async => (await runDb(
    tester,
    () => db.categoriesDao.watchByType(CategoryType.expense).first,
  )).first.id;

  Future<void> openRecurringPage(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilFound(tester, find.text('固定收支'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('固定收支'));
    await pumpUntilFound(tester, find.byTooltip('新增固定收支'));
    await pumpUntilSettled(tester);
  }

  Finder formScrollable() => find
      .descendant(
        of: find.byType(TransactionFormPage),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> pick(WidgetTester tester, Key dropdown, String item) async {
    // 輸入框還有焦點的話，重畫時會自己捲回輸入框，先收起鍵盤。
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(dropdown),
      200,
      scrollable: formScrollable(),
    );
    await tester.ensureVisible(find.byKey(dropdown));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(dropdown));
    await pumpUntilFound(tester, find.text(item));
    await pumpUntilSettled(tester);
    await tester.tap(find.text(item).last);
    await pumpUntilSettled(tester);
  }

  /// 提示訊息會蓋住表單最下面的儲存按鈕；測試裡的時間是假的，它不會自己消失，手動收掉。
  void dismissSnackBar(WidgetTester tester) => tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar();

  Future<void> save(WidgetTester tester) => scrollToAndTap(
    tester,
    find.text('儲存'),
    page: find.byType(TransactionFormPage),
  );

  testWidgets('新增、修改、暫停固定收支', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));
    await openRecurringPage(tester);
    expect(find.text('還沒有固定收支'), findsOneWidget);

    await tester.tap(find.byTooltip('新增固定收支'));
    await pumpUntilFound(tester, find.text('新增固定收支'));
    await pumpUntilSettled(tester);

    // 沒填名稱不能儲存
    await tester.enterText(find.byKey(const Key('amount')), '9000');
    await save(tester);
    await pumpUntilFound(tester, find.text('請輸入名稱'));
    dismissSnackBar(tester);

    // 儲存按鈕在最下面，名稱欄已經捲出畫面（ListView 不會建立畫面外太遠的欄位），先捲回去。
    final name = find.byKey(const Key('recurring-name'));
    await tester.scrollUntilVisible(name, -300, scrollable: formScrollable());
    await pumpUntilSettled(tester);
    await tester.enterText(name, '房租');
    await pick(tester, const Key('repeat-day'), '5 號');
    expect(
      tester.widget<Text>(find.byKey(const Key('upcoming'))).data,
      '接下來：12月5日、1月5日、2月5日',
    );
    await save(tester);
    await pumpUntilFound(tester, find.text('已新增固定收支'));
    await pumpUntilSettled(tester);
    dismissSnackBar(tester);
    expect(find.text('房租'), findsOneWidget);
    expect(find.text('每月 5 號・下次 12/5'), findsOneWidget);
    expect(find.text('-\$9,000'), findsOneWidget);

    // 修改金額
    await tester.tap(find.text('房租'));
    await pumpUntilFound(tester, find.text('編輯固定收支'));
    await pumpUntilSettled(tester);
    expect(find.text('9000'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('amount')), '9500');
    await save(tester);
    await pumpUntilFound(tester, find.text('已更新固定收支'));
    await pumpUntilSettled(tester);
    dismissSnackBar(tester);
    expect(find.text('-\$9,500'), findsOneWidget);

    // 暫停
    await tester.tap(find.text('房租'));
    await pumpUntilFound(tester, find.byTooltip('暫停'));
    await pumpUntilSettled(tester);
    await tester.tap(find.byTooltip('暫停'));
    await pumpUntilFound(tester, find.text('每月 5 號・暫停中'));

    final rule = (await runDb(tester, () => db.recurringDao.all())).single;
    expect(rule.isPaused, isTrue);
    expect(rule.amount, 9500);
  });

  testWidgets('打開 App 時自動記入到期的，可以查看記了哪些，明細上有標示', (tester) async {
    final category = await food(tester);
    await runDb(
      tester,
      () => db.recurringDao.createRule(
        RecurringEntry(
          name: '訂閱',
          type: TransactionType.expense,
          amount: 390,
          accountId: 1,
          categoryId: category,
          note: 'Netflix',
        ),
        Schedule(unit: RepeatUnit.month, day: 1, start: DateTime(2026, 11, 1)),
        today: DateTime(2026, 11, 1),
      ),
    );

    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('已自動記入 2 筆固定收支'));
    // 12/1 這一筆在這個月的明細上，有固定收支的圖示。
    await pumpUntilFound(tester, find.textContaining('Netflix'));
    expect(find.byIcon(Icons.repeat), findsOneWidget);

    await pumpUntilSettled(tester); // 等提示訊息滑進來
    await tester.tap(find.text('查看'));
    await pumpUntilFound(tester, find.text('自動記入的固定收支'));
    await pumpUntilSettled(tester);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('Netflix'),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('到期時先確認：底部提示 → 改金額記入、略過', (tester) async {
    final category = await food(tester);
    await runDb(tester, () async {
      for (final name in ['電費', '水費']) {
        await db.recurringDao.createRule(
          RecurringEntry(
            name: name,
            type: TransactionType.expense,
            amount: 1000,
            accountId: 1,
            categoryId: category,
            confirmFirst: true,
          ),
          Schedule(
            unit: RepeatUnit.month,
            day: 1,
            start: DateTime(2026, 12, 1),
          ),
          today: DateTime(2026, 12, 1),
        );
      }
    });

    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('2 筆固定收支到期，等你確認金額'));
    await tester.tap(find.byKey(const Key('pending-recurring-banner')));
    await pumpUntilFound(tester, find.text('確認固定收支'));
    await pumpUntilSettled(tester);

    final rules = await runDb(tester, () => db.recurringDao.all());
    final power = rules.firstWhere((r) => r.name == '電費');
    final water = rules.firstWhere((r) => r.name == '水費');
    final powerCard = find.byKey(
      ValueKey('pending-${power.id}-${DateTime(2026, 12, 1)}'),
    );
    final waterCard = find.byKey(
      ValueKey('pending-${water.id}-${DateTime(2026, 12, 1)}'),
    );

    await tester.enterText(
      find.byKey(ValueKey('confirm-amount-${power.id}')),
      '1234',
    );
    await tester.tap(find.descendant(of: powerCard, matching: find.text('記入')));
    await pumpUntilFound(tester, find.text('已記入「電費」'));
    await pumpUntilGone(tester, powerCard);

    await tester.tap(find.descendant(of: waterCard, matching: find.text('略過')));
    await pumpUntilFound(tester, find.text('沒有等待確認的固定收支'));

    final entries = await runDb(tester, () => db.transactionsDao.allDetails());
    expect(entries.single.entry.amount, 1234);
    expect(entries.single.entry.recurringId, power.id);

    await tester.tap(find.byType(BackButton));
    await pumpUntilGone(
      tester,
      find.byKey(const Key('pending-recurring-banner')),
    );
  });

  testWidgets('從紀錄找出建議 → 一鍵帶入表單 → 建立後建議消失', (tester) async {
    final category = await food(tester);
    await runDb(tester, () async {
      for (var m = 1; m <= 11; m++) {
        await db.transactionsDao.addExpense(
          amount: 390,
          accountId: 1,
          categoryId: category,
          date: DateTime(2026, m, 15),
          note: 'Netflix',
        );
      }
    });
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));
    await openRecurringPage(tester);

    await tester.tap(find.byTooltip('從紀錄找出建議'));
    await pumpUntilFound(tester, find.byKey(const ValueKey('suggestion-0')));
    await pumpUntilSettled(tester);
    expect(find.textContaining('每月 15 號・最近 12 個月有 11 個月'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('suggestion-0')));
    await pumpUntilFound(tester, find.text('新增固定收支'));
    await pumpUntilSettled(tester);
    // 名稱和備註都帶入 Netflix。
    expect(
      find.descendant(
        of: find.byKey(const Key('recurring-name')),
        matching: find.text('Netflix'),
      ),
      findsOneWidget,
    );
    expect(find.text('390'), findsOneWidget);
    await save(tester);
    await pumpUntilFound(tester, find.text('已新增固定收支'));
    await pumpUntilFound(tester, find.textContaining('沒有找到每個月固定出現的收支'));

    final rule = (await runDb(tester, () => db.recurringDao.all())).single;
    expect(rule.name, 'Netflix');
    expect(rule.day, 15);
    expect(rule.nextDue, '2026-12-15');
  });

  testWidgets('編輯紀錄時「設成固定收支」', (tester) async {
    final category = await food(tester);
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 450,
        accountId: 1,
        categoryId: category,
        date: DateTime(2026, 12, 1),
        note: '健身房',
      ),
    );
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.textContaining('健身房'));
    await tester.tap(find.textContaining('健身房'));
    await pumpUntilFound(tester, find.text('編輯紀錄'));
    await pumpUntilSettled(tester);

    await tester.tap(find.byTooltip('設成固定收支'));
    await pumpUntilFound(tester, find.text('新增固定收支'));
    await pumpUntilSettled(tester);
    await save(tester);
    await pumpUntilFound(tester, find.text('已新增固定收支'));
    expect(find.text('編輯紀錄'), findsOneWidget); // 回到原本的紀錄

    final rule = (await runDb(tester, () => db.recurringDao.all())).single;
    expect(rule.name, '健身房');
    expect(rule.amount, 450);
    expect(rule.day, 1);
    // 今天是 12/2，12/1 已經過了：下次是 1/1，不會重複記 12/1。
    expect(rule.nextDue, '2027-01-01');
  });

  testWidgets('共幾期：填總期數和已繳期數，清單顯示還剩幾期、還要繳多少', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));
    await openRecurringPage(tester);

    await tester.tap(find.byTooltip('新增固定收支'));
    await pumpUntilFound(tester, find.text('新增固定收支'));
    await pumpUntilSettled(tester);
    await tester.enterText(find.byKey(const Key('recurring-name')), '車貸');
    await tester.enterText(find.byKey(const Key('amount')), '8000');
    await pick(tester, const Key('repeat-day'), '5 號');

    FocusManager.instance.primaryFocus?.unfocus();
    await scrollToAndTap(
      tester,
      find.text('共幾期'),
      page: find.byType(TransactionFormPage),
    );
    await pumpUntilFound(tester, find.byKey(const Key('total-count')));
    await pumpUntilSettled(tester);

    // 沒填期數不能儲存
    await save(tester);
    await pumpUntilSettled(tester);
    expect(find.text('請輸入期數'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('total-count')), '60');
    await tester.enterText(find.byKey(const Key('paid-before')), '24');
    await pumpUntilSettled(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('count-hint'))).data,
      '已繳 24 期不補記，從開始日期起再記 36 期，最後一期是 2029年11月5日',
    );
    await save(tester);
    await pumpUntilFound(tester, find.text('已新增固定收支'));
    await pumpUntilSettled(tester);
    dismissSnackBar(tester);

    // 分在「分期・有期限」：進度條、期數、還要繳多少；組的小計和上方總計。
    expect(find.text('分期・有期限'), findsOneWidget);
    expect(find.text('每月 5 號・下次 12/5'), findsOneWidget);
    expect(find.text('24／60 期'), findsOneWidget);
    expect(
      find.text('還要繳 \$288,000', findRichText: true),
      findsNWidgets(2), // 這一項，和組的小計
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('to-pay'))).data,
      '\$288,000',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('monthly-out'))).data,
      '≈ \$8,000',
    );
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(24 / 60, 1e-9));

    // 再打開：結束方式還是「共幾期」，期數都在。
    await tester.tap(find.text('車貸'));
    await pumpUntilFound(tester, find.text('編輯固定收支'));
    await pumpUntilSettled(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('total-count')),
      200,
      scrollable: formScrollable(),
    );
    expect(find.text('60'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);

    final rule = (await runDb(tester, () => db.recurringDao.all())).single;
    expect(rule.totalCount, 60);
    expect(rule.paidBefore, 24);
    expect(rule.endDate, '2029-11-05');
  });
}
