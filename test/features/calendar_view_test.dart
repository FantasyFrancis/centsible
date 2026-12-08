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

  /// 月曆上某一天的格子。
  Finder dayCell(String dateKey) => find.byKey(ValueKey('day-$dateKey'));

  /// 準備資料：12/2（今天）午餐 120、薪資 50,000；12/5 衣服 12,345；11/20 交通 60。
  Future<void> seed(WidgetTester tester) async {
    await runDb(tester, () async {
      final expense = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      int id(List<Category> list, String name) =>
          list.firstWhere((c) => c.name == name).id;
      final dao = db.transactionsDao;
      await dao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: id(expense, '飲食'),
        date: DateTime(2026, 12, 2),
        note: '午餐',
      );
      await dao.addIncome(
        amount: 50000,
        accountId: 2,
        categoryId: id(income, '主動收入'),
        date: DateTime(2026, 12, 2),
      );
      await dao.addExpense(
        amount: 12345,
        accountId: 1,
        categoryId: id(expense, '交通'),
        date: DateTime(2026, 12, 5),
        note: '外套',
      );
      await dao.addExpense(
        amount: 60,
        accountId: 1,
        categoryId: id(expense, '娛樂'),
        date: DateTime(2026, 11, 20),
      );
    });
  }

  /// 打開 App，切換到月曆檢視。
  Future<void> openCalendar(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byTooltip('月曆檢視'));
    await tester.tap(find.byTooltip('月曆檢視'));
    await pumpUntilFound(tester, dayCell('2026-12-01'));
    await pumpUntilSettled(tester);
  }

  /// 在格子裡找文字。
  Finder inCell(String dateKey, String text) =>
      find.descendant(of: dayCell(dateKey), matching: find.text(text));

  testWidgets('格子顯示每天的收入與支出，大金額用「萬」', (tester) async {
    await seed(tester);
    await openCalendar(tester);

    expect(inCell('2026-12-02', '120'), findsOneWidget);
    expect(inCell('2026-12-02', '5萬'), findsOneWidget);
    expect(inCell('2026-12-05', '1.2萬'), findsOneWidget);
    // 沒有紀錄的日子只有日期數字。
    expect(
      find.descendant(of: dayCell('2026-12-03'), matching: find.byType(Text)),
      findsOneWidget,
    );
    // 月份總計照樣顯示在最上面。
    expect(find.text('-\$37,535'), findsNothing); // 結餘是正的
    expect(find.text('\$37,535'), findsOneWidget);
  });

  testWidgets('預設選今天，下方列出今天的紀錄；點別天就換成那天', (tester) async {
    await seed(tester);
    await openCalendar(tester);

    expect(find.text('12月2日 星期三'), findsOneWidget);
    expect(find.textContaining('午餐'), findsOneWidget);
    expect(find.textContaining('外套'), findsNothing);

    await tester.tap(dayCell('2026-12-05'));
    await tester.pump();
    expect(find.text('12月5日 星期六'), findsOneWidget);
    expect(find.textContaining('外套'), findsOneWidget);
    expect(find.textContaining('午餐'), findsNothing);
  });

  testWidgets('格子有給螢幕閱讀器念的說明', (tester) async {
    final handle = tester.ensureSemantics();
    await seed(tester);
    await openCalendar(tester);

    expect(
      tester.getSemantics(dayCell('2026-12-02')),
      matchesSemantics(
        label: '12月2日 星期三，今天，收入 50,000 元，支出 120 元',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('沒有紀錄的日子可以直接在那天記一筆', (tester) async {
    await openCalendar(tester);
    await tester.tap(dayCell('2026-12-10'));
    await tester.pump();
    expect(find.text('12月10日沒有紀錄'), findsOneWidget);

    await tester.tap(find.text('在這天記一筆'));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
    expect(find.text('2026年12月10日 星期四'), findsOneWidget);
  });

  testWidgets('月曆檢視裡按 ＋，預設日期是選到的那天', (tester) async {
    await openCalendar(tester);
    await tester.tap(dayCell('2026-12-24'));
    await tester.pump();

    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
    expect(find.text('2026年12月24日 星期四'), findsOneWidget);

    // 存一筆，格子馬上出現金額。
    await tester.enterText(find.byKey(const Key('amount')), '300');
    await scrollToAndTap(
      tester,
      find.text('儲存'),
      page: find.byType(TransactionFormPage),
    );
    await pumpUntilGone(tester, find.byType(TransactionFormPage));
    await pumpUntilSettled(tester);
    expect(inCell('2026-12-24', '300'), findsOneWidget);
  });

  testWidgets('切回列表後按 ＋，仍然預設今天', (tester) async {
    await openCalendar(tester);
    await tester.tap(dayCell('2026-12-24'));
    await tester.pump();
    await tester.tap(find.byTooltip('列表檢視'));
    await pumpUntilFound(tester, find.text('這個月還沒有紀錄'));

    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('amount')));
    await pumpUntilSettled(tester);
    expect(find.text('2026年12月2日 星期三'), findsOneWidget);
  });

  testWidgets('往右滑看上個月，往左滑回來', (tester) async {
    await seed(tester);
    await openCalendar(tester);

    // fling：快速滑動後放開，模擬手指一撥。
    await tester.fling(dayCell('2026-12-16'), const Offset(300, 0), 1000);
    await pumpUntilFound(tester, find.text('2026年11月'));
    await pumpUntilFound(tester, dayCell('2026-11-20'));
    await pumpUntilSettled(tester);
    expect(inCell('2026-11-20', '60'), findsOneWidget);
    // 換月份後選到那個月的 1 號。
    expect(find.text('11月1日沒有紀錄'), findsOneWidget);

    await tester.fling(dayCell('2026-11-18'), const Offset(-300, 0), 1000);
    await pumpUntilFound(tester, find.text('2026年12月'));
  });

  testWidgets('慢慢拖一點點不會換月份', (tester) async {
    await openCalendar(tester);
    await tester.drag(dayCell('2026-12-16'), const Offset(40, 0));
    await pumpUntilSettled(tester);
    expect(find.text('2026年12月'), findsOneWidget);
  });
}
