import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
import 'package:centsible/features/search/search_page.dart';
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

  Future<int> categoryId(WidgetTester tester, String name) async {
    final list = await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    );
    return list.firstWhere((c) => c.name == name).id;
  }

  /// 現金帳戶的幾筆支出：11/20 早餐 80、12/1 星巴克 150、12/2 全聯 600，
  /// 和 12/1 銀行的薪水 50,000。
  Future<void> seed(WidgetTester tester) async {
    final food = await categoryId(tester, '飲食');
    final income = await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.income).first,
    );
    await runDb(tester, () async {
      final dao = db.transactionsDao;
      await dao.addExpense(
        amount: 80,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 11, 20),
        note: '早餐',
      );
      await dao.addExpense(
        amount: 150,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 1),
        note: '星巴克 拿鐵',
      );
      await dao.addExpense(
        amount: 600,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 12, 2),
        note: '全聯',
      );
      await dao.addIncome(
        amount: 50000,
        accountId: 2,
        categoryId: income.first.id,
        date: DateTime(2026, 12, 1),
        note: '薪水',
      );
    });
  }

  Finder inSearch(Finder finder) =>
      find.descendant(of: find.byType(SearchPage), matching: finder);

  Future<void> openSearchTab(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(NavigationDestination, '搜尋'));
    await pumpUntilFound(tester, find.byKey(const Key('search-hint')));
    await pumpUntilSettled(tester);
  }

  /// 打字，過 0.3 秒才會搜尋。結果由呼叫的人等。
  Future<void> typeKeyword(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('search-field')), text);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> waitCount(WidgetTester tester, String text) =>
      pumpUntilFound(tester, find.text(text));

  testWidgets('導覽列有五個分頁，搜尋在「更多」前面；沒有條件時顯示說明', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilSettled(tester);
    final labels = tester
        .widgetList<NavigationDestination>(find.byType(NavigationDestination))
        .map((d) => d.label);
    expect(labels, ['明細', '統計', '帳戶', '搜尋', '更多']);

    await openSearchTab(tester);
    expect(find.text('輸入備註裡的字找紀錄'), findsOneWidget);
    // 搜尋分頁沒有新增按鈕。
    expect(find.byTooltip('新增紀錄'), findsNothing);
  });

  testWidgets('明細頁的搜尋按鈕切到搜尋分頁並跳出鍵盤', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('records-search')));
    await pumpUntilFound(tester, find.byKey(const Key('search-hint')));
    await pumpUntilSettled(tester);

    final field = tester.widget<TextField>(
      find.byKey(const Key('search-field')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 3);
  });

  testWidgets('打備註裡的字：列出符合的紀錄、筆數和合計；清除後回到說明', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await openSearchTab(tester);

    await typeKeyword(tester, '星巴克');
    await waitCount(tester, '找到 1 筆');
    expect(inSearch(find.text('星巴克 拿鐵・現金')), findsOneWidget);
    expect(inSearch(find.text('全聯・現金')), findsNothing);
    expect(inSearch(find.text('-\$150')), findsWidgets);

    // 分類名稱不比對：備註裡沒有「飲食」。
    await typeKeyword(tester, '飲食');
    await pumpUntilFound(tester, find.byKey(const Key('search-empty')));

    await tester.tap(find.byKey(const Key('search-clear')));
    await pumpUntilFound(tester, find.byKey(const Key('search-hint')));
  });

  testWidgets('篩選類型：底部面板勾選後按完成；清除篩選', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await openSearchTab(tester);

    await tester.tap(find.byKey(const Key('filter-type')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('pick-type-income')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pick-done')));
    await waitCount(tester, '找到 1 筆');
    await pumpUntilSettled(tester);
    expect(inSearch(find.text('薪水・銀行')), findsOneWidget);
    // 按鈕上顯示選了什麼。
    expect(
      find.descendant(
        of: find.byKey(const Key('filter-type')),
        matching: find.text('收入'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('filter-clear')));
    await pumpUntilFound(tester, find.byKey(const Key('search-hint')));
  });

  testWidgets('分類：勾主分類包含子分類；子分類可以單獨勾', (tester) async {
    await seed(tester);
    final food = await categoryId(tester, '飲食');
    final sub = await runDb(
      tester,
      () async => (await db.subcategoriesDao.watchAllGrouped().first)[food]!,
    );
    // 全聯 600 填了第一個子分類，其他兩筆飲食沒有子分類。
    await runDb(tester, () async {
      final row = (await db.transactionsDao.search(
        const RecordSearch(keyword: '全聯'),
        limit: 10,
      )).items.single.entry;
      await db.transactionsDao.updateEntry(
        row.id,
        TransactionsCompanion(subcategoryId: Value(sub.first.id)),
      );
    });
    await pumpApp(tester, db);
    await openSearchTab(tester);

    Finder chipText(String text) => find.descendant(
      of: find.byKey(const Key('filter-category')),
      matching: find.text(text),
    );
    bool? checked(String key) =>
        tester.widget<CheckboxListTile>(find.byKey(Key(key))).value;
    Future<void> open() async {
      await tester.tap(find.byKey(const Key('filter-category')));
      await pumpUntilSettled(tester);
    }

    Future<void> done(String count) async {
      await tester.tap(find.byKey(const Key('pick-done')));
      await waitCount(tester, count);
      await pumpUntilSettled(tester);
    }

    // 勾主分類：三筆飲食都找得到。展開後子分類和「沒有子分類」都是勾的。
    await open();
    await tester.tap(find.byKey(Key('pick-category-$food')));
    await tester.pump();
    await tester.tap(find.byKey(Key('expand-category-$food')));
    await tester.pump();
    expect(checked('pick-subcategory-${sub.first.id}'), isTrue);
    expect(checked('pick-bare-$food'), isTrue);
    await done('找到 3 筆');
    expect(chipText('飲食'), findsOneWidget);

    // 取消「沒有子分類」：主分類變成一槓，只剩填了子分類的全聯。
    await open();
    // 只勾了一部分的主分類會自動展開，不用再點箭頭。
    await tester.tap(find.byKey(Key('expand-category-$food')));
    await tester.pump();
    await tester.tap(find.byKey(Key('pick-bare-$food')));
    await tester.pump();
    expect(checked('pick-category-$food'), isNull);
    await done('找到 1 筆');
    expect(inSearch(find.textContaining('全聯')), findsWidgets);

    // 再勾回來：子分類全部勾齊，自動變回整個主分類。
    await open();
    expect(checked('pick-category-$food'), isNull);
    await tester.tap(find.byKey(Key('pick-bare-$food')));
    await tester.pump();
    expect(checked('pick-category-$food'), isTrue);

    // 不限，再只勾一個子分類（不必先勾主分類）。
    await tester.tap(find.byKey(const Key('pick-none')));
    await tester.pump();
    expect(checked('pick-category-$food'), isFalse);
    await tester.tap(find.byKey(Key('pick-subcategory-${sub.first.id}')));
    await tester.pump();
    await done('找到 1 筆');
    expect(chipText('飲食・${sub.first.name}'), findsOneWidget);
  });

  testWidgets('日期選「本月」：不含上個月的紀錄', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await openSearchTab(tester);

    await tester.tap(find.byKey(const Key('filter-date')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('date-thisMonth')));
    await waitCount(tester, '找到 3 筆');
    await pumpUntilSettled(tester);
    expect(inSearch(find.text('早餐・現金')), findsNothing);
  });

  testWidgets('金額：最少比最多大時提示；設好後按鈕顯示範圍', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await openSearchTab(tester);

    await tester.tap(find.byKey(const Key('filter-amount')));
    await pumpUntilSettled(tester);
    await tester.enterText(find.byKey(const Key('amount-min')), '500');
    await tester.enterText(find.byKey(const Key('amount-max')), '100');
    await tester.tap(find.byKey(const Key('amount-ok')));
    await tester.pump();
    expect(find.text('最少不能比最多大'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('amount-max')), '1000');
    await tester.tap(find.byKey(const Key('amount-ok')));
    await waitCount(tester, '找到 1 筆');
    await pumpUntilSettled(tester);
    expect(inSearch(find.text('全聯・現金')), findsOneWidget);
    expect(find.text('\$500～1,000'), findsOneWidget);
  });

  testWidgets('點結果可以編輯；改了備註之後結果跟著更新', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await openSearchTab(tester);
    await typeKeyword(tester, '全聯');
    await waitCount(tester, '找到 1 筆');

    await tester.tap(inSearch(find.text('全聯・現金')));
    await pumpUntilFound(tester, find.byType(TransactionFormPage));
    await pumpUntilSettled(tester);

    // 直接改資料庫，模擬存檔（表單的操作在 records_page_test 測過）。
    final id = await runDb(
      tester,
      () async => (await db.transactionsDao.allDetails())
          .firstWhere((d) => d.entry.note == '全聯')
          .entry
          .id,
    );
    await runDb(
      tester,
      () => db.transactionsDao.updateEntry(
        id,
        const TransactionsCompanion(note: Value('家樂福')),
      ),
    );
    Navigator.of(tester.element(find.byType(TransactionFormPage))).pop();
    await pumpUntilGone(tester, find.byType(TransactionFormPage));
    await pumpUntilFound(tester, find.byKey(const Key('search-empty')));
  });

  testWidgets('結果很多時分批載入，捲到底再載下一批，每天的小計是完整的', (tester) async {
    final food = await categoryId(tester, '飲食');
    // 2026/1/1 起 150 天，每天 3 筆「午餐」，共 450 筆。
    await runDb(
      tester,
      () => db.batch((b) {
        for (var day = 0; day < 150; day++) {
          final date = DateTime(2026, 1, 1 + day);
          final key =
              '${date.year}-${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';
          for (var i = 0; i < 3; i++) {
            b.insert(
              db.transactions,
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 100,
                accountId: 1,
                categoryId: Value(food),
                occurredOn: key,
                note: const Value('午餐'),
              ),
            );
          }
        }
      }),
    );
    await pumpApp(tester, db);
    await openSearchTab(tester);
    await typeKeyword(tester, '午餐');
    await waitCount(tester, '找到 450 筆');
    // 合計是全部 450 筆的，不是只有載入的。
    expect(inSearch(find.text('-\$45,000')), findsOneWidget);

    // 最舊的一天（1/1）一開始還沒載入，捲到底才會出現。
    final oldest = inSearch(find.text('1月1日 星期四'));
    expect(oldest, findsNothing);
    for (var i = 0; i < 60 && oldest.evaluate().isEmpty; i++) {
      await tester.drag(
        inSearch(find.byType(CustomScrollView)),
        const Offset(0, -3000),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(oldest, findsOneWidget);
    // 每天 3 筆 × 100：當天小計 300，不會只載到一半。
    final header = find.ancestor(of: oldest, matching: find.byType(Row)).first;
    expect(
      find.descendant(of: header, matching: find.text('-\$300')),
      findsOneWidget,
    );
  });
}
