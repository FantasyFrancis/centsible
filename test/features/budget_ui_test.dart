// 階段 18：預算的畫面流程。
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:centsible/features/budget/budget_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<void> openStats(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilSettled(tester);
  }

  Future<void> setAmount(
    WidgetTester tester,
    Finder tile,
    String amount,
  ) async {
    await scrollToAndTap(tester, tile, page: find.byType(BudgetPage));
    await pumpUntilFound(tester, find.byKey(const Key('budget-amount')));
    await tester.enterText(find.byKey(const Key('budget-amount')), amount);
    await tester.tap(find.text('儲存'));
    await pumpUntilSettled(tester);
  }

  testWidgets('設定總預算和分類預算；本月顯示還能花多少，扣掉還沒到期的固定支出', (tester) async {
    final food = await runDb(
      tester,
      () async =>
          (await db.categoriesDao.watchByType(CategoryType.expense).first)
              .first,
    );
    await runDb(tester, () async {
      await db.transactionsDao.addEntry(
        type: TransactionType.expense,
        amount: 5000,
        accountId: 1,
        categoryId: food.id,
        date: DateTime(2026, 12, 1),
      );
      await db.recurringDao.createRule(
        RecurringEntry(
          name: '健身房',
          type: TransactionType.expense,
          amount: 1000,
          accountId: 1,
          categoryId: food.id,
        ),
        Schedule(unit: RepeatUnit.month, day: 20, start: DateTime(2026, 12, 1)),
        today: DateTime(2026, 12, 1),
      );
    });

    await pumpApp(tester, db);
    await pumpUntilSettled(tester);
    await openStats(tester);
    await tester.tap(find.byKey(const Key('budget-setup')));
    await pumpUntilFound(tester, find.byType(BudgetPage));
    await pumpUntilSettled(tester);

    await setAmount(tester, find.byKey(const Key('budget-total')), '20000');
    expect(find.text('\$20,000'), findsOneWidget);
    // 金額 0 不能儲存
    await scrollToAndTap(
      tester,
      find.byKey(const Key('budget-total')),
      page: find.byType(BudgetPage),
    );
    await pumpUntilFound(tester, find.byKey(const Key('budget-amount')));
    await tester.enterText(find.byKey(const Key('budget-amount')), '0');
    await tester.tap(find.text('儲存'));
    await pumpUntilSettled(tester);
    expect(find.text('請輸入大於 0 的金額'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await pumpUntilSettled(tester);

    await setAmount(
      tester,
      find.byKey(ValueKey('budget-category-${food.id}')),
      '5500',
    );

    await tester.tap(find.byType(BackButton)); // 見 account_detail_test 的說明
    await pumpUntilFound(tester, find.byKey(const Key('budget-card')));
    await pumpUntilSettled(tester);

    // 20,000 − 已花 5,000 − 12/20 的健身房 1,000
    expect(
      tester.widget<Text>(find.byKey(const Key('budget-left'))).data,
      '\$14,000',
    );
    expect(find.textContaining('還沒到期的固定支出 \$1,000'), findsOneWidget);
    // 12/2 才過了 6%，已經花了 25%
    expect(find.byKey(const Key('budget-too-fast')), findsOneWidget);
    // 分類：5,500 − 5,000 − 1,000
    expect(find.text('超支 \$500'), findsOneWidget);

    final budgets = await runDb(tester, () => db.budgetsDao.watchAll().first);
    expect(
      {for (final b in budgets) b.categoryId: b.amount},
      {null: 20000, food.id: 5500},
    );
  });

  testWidgets('移除預算後回到「設定每月預算」入口', (tester) async {
    await runDb(tester, () => db.budgetsDao.setBudget(amount: 10000));
    await pumpApp(tester, db);
    await pumpUntilSettled(tester);
    await openStats(tester);
    expect(find.byKey(const Key('budget-card')), findsOneWidget);

    await tester.tap(find.byTooltip('設定預算'));
    await pumpUntilFound(tester, find.byType(BudgetPage));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('budget-total')));
    await pumpUntilFound(tester, find.text('移除'));
    await tester.tap(find.text('移除'));
    await pumpUntilSettled(tester);
    await tester.tap(find.byType(BackButton)); // 見 account_detail_test 的說明
    await pumpUntilFound(tester, find.byKey(const Key('budget-setup')));
  });
}
