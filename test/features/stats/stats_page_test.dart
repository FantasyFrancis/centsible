import 'package:centsible/data/database.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  /// 12 月：食 600（12/1 100、12/2 500）、衣 300（12/2）、行 100（12/5）、薪資 50,000。
  /// 11 月：樂 60。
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
      Future<void> spend(int amount, String category, DateTime date) =>
          dao.addExpense(
            amount: amount,
            accountId: 1,
            categoryId: id(expense, category),
            date: date,
          );
      await spend(100, '飲食', DateTime(2026, 12, 1));
      await spend(500, '飲食', DateTime(2026, 12, 2));
      await spend(300, '交通', DateTime(2026, 12, 2));
      await spend(100, '娛樂', DateTime(2026, 12, 5));
      await spend(60, '電信', DateTime(2026, 11, 20));
      await dao.addIncome(
        amount: 50000,
        accountId: 2,
        categoryId: id(income, '主動收入'),
        date: DateTime(2026, 12, 2),
      );
      // 轉帳不應該出現在統計裡
      await dao.addTransfer(
        amount: 7777,
        fromAccountId: 1,
        toAccountId: 2,
        date: DateTime(2026, 12, 3),
      );
    });
  }

  Future<void> openStats(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '統計'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilSettled(tester);
  }

  PieChartData pie(WidgetTester tester) =>
      tester.widget<PieChart>(find.byKey(const Key('category-pie'))).data;
  BarChartData bars(WidgetTester tester) =>
      tester.widget<BarChart>(find.byKey(const Key('daily-bars'))).data;
  String caption(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('daily-caption'))).data!;

  testWidgets('支出圓餅圖：依金額排序，顏色用分類的顏色，轉帳不算', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    expect(find.text('支出合計'), findsOneWidget);
    expect(find.text('\$1,000'), findsOneWidget);
    final sections = pie(tester).sections;
    expect([for (final s in sections) s.value], [600, 300, 100]);
    final food = await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    );
    expect(sections.first.color, Color(food.first.color));

    // 圖例：名稱、百分比、金額，順序和圓餅圖一樣。
    final tiles = find.byType(ListTile);
    expect(
      tester.getTopLeft(find.widgetWithText(ListTile, '飲食')).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(ListTile, '交通')).dy),
    );
    expect(find.text('60.0%'), findsOneWidget);
    expect(find.text('30.0%'), findsOneWidget);
    expect(find.text('10.0%'), findsOneWidget);
    expect(tiles, findsNWidgets(3));
  });

  testWidgets('點圖例：扇形凸出，中間顯示那個分類；再點一次取消', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    await tester.tap(find.widgetWithText(ListTile, '交通'));
    await pumpUntilSettled(tester);
    expect([for (final s in pie(tester).sections) s.radius], [48, 56, 48]);
    // 中間的文字換成「衣 $300」。圖例裡也有一個「衣」，金額是有負號的 -$300。
    expect(find.text('交通'), findsNWidgets(2));
    expect(find.text('\$300'), findsOneWidget);
    expect(find.text('-\$300'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, '交通'));
    await pumpUntilSettled(tester);
    expect([for (final s in pie(tester).sections) s.radius], [48, 48, 48]);
    expect(find.text('支出合計'), findsOneWidget);
  });

  testWidgets('點扇形也會選取', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    // 食佔 60%，從 12 點鐘順時針到 216 度；3 點鐘方向（90 度）一定是食。
    final center = tester.getCenter(find.byKey(const Key('category-pie')));
    await tester.tapAt(center + const Offset(84, 0));
    await pumpUntilSettled(tester);
    expect(pie(tester).sections.first.radius, 56);
    expect(find.text('\$600'), findsOneWidget); // 中間；圖例裡是 -$600
  });

  testWidgets('切換到收入', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    await tester.tap(
      find.widgetWithText(SegmentedButton<TransactionType>, '收入'),
    );
    await pumpUntilSettled(tester);
    expect(find.text('收入合計'), findsOneWidget);
    expect([for (final s in pie(tester).sections) s.value], [50000]);
    expect(find.text('每日收入'), findsOneWidget);
  });

  testWidgets('每日趨勢：每天一根，日平均只算到今天，點長條顯示那天', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('daily-bars')));
    await tester.ensureVisible(find.byKey(const Key('daily-bars')));
    await pumpUntilSettled(tester);

    final groups = bars(tester).barGroups;
    expect(groups.length, 31);
    expect(groups[0].barRods.single.toY, 100);
    expect(groups[1].barRods.single.toY, 800);
    expect(groups[4].barRods.single.toY, 100); // 12/5 預先記的帳也畫出來
    // 今天是 12/2：(100 + 800) / 2 = 450，12/5 的不算。
    expect(find.text('日平均 \$450'), findsOneWidget);
    expect(caption(tester), '最高：12月2日 \$800');

    // 點 12/1 那一根
    final chart = tester.getRect(find.byKey(const Key('daily-bars')));
    // 縱軸畫在圖表外面（階段 13.1），1 號在圖表最左邊的那一格中間。
    await tester.tapAt(
      Offset(chart.left + chart.width / 31 / 2, chart.bottom - 30),
    );
    await pumpUntilSettled(tester);
    expect(caption(tester), '12月1日 支出 \$100');
    // 長條上方浮出提示框
    expect(bars(tester).barGroups[0].showingTooltipIndicators, [0]);
    expect(bars(tester).barGroups[1].showingTooltipIndicators, isEmpty);
    // 縱軸：整數刻度（最高 800 → 0、200、400、600、800）
    final axis = find.byKey(const Key('chart-axis'));
    for (final label in ['0', '200', '400', '600', '800']) {
      expect(
        find.descendant(of: axis, matching: find.text(label)),
        findsOneWidget,
      );
    }
  });

  testWidgets('換月份：統計跟著明細頁同一個月份', (tester) async {
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    await tester.tap(find.byTooltip('上個月'));
    await pumpUntilFound(tester, find.text('2026年11月'));
    await pumpUntilSettled(tester);
    expect([for (final s in pie(tester).sections) s.value], [60]);
    // 過去的月份：60 / 30 天 = 2
    expect(find.text('日平均 \$2'), findsOneWidget);

    // 回明細頁，也是 11 月。
    await tester.tap(find.widgetWithText(NavigationDestination, '明細'));
    await pumpUntilSettled(tester);
    expect(find.text('2026年11月'), findsOneWidget);
  });

  testWidgets('沒有紀錄時顯示空狀態', (tester) async {
    await openStats(tester);
    await pumpUntilFound(tester, find.text('這個月沒有支出紀錄'));
    expect(find.byType(PieChart), findsNothing);
    expect(caption(tester), '這個月沒有支出');
  });

  testWidgets('圖表有給螢幕閱讀器念的說明', (tester) async {
    final handle = tester.ensureSemantics();
    await seed(tester);
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));

    expect(
      find.bySemanticsLabel('支出分類圓餅圖，合計 1,000 元，飲食 60.0%，交通 30.0%，娛樂 10.0%'),
      findsOneWidget,
    );
    // 長條圖在下方，捲到它才會被建立。
    await tester.scrollUntilVisible(
      find.byKey(const Key('daily-bars')),
      200,
      // 統計頁有分頁（本身也是可以捲動的元件），指定捲動「本月」的清單。
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpUntilSettled(tester);
    expect(
      find.bySemanticsLabel('每日支出長條圖，最高是 12月2日 800 元，日平均 450 元'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('點分類：下方展開子分類明細；沒用到子分類的分類不展開', (tester) async {
    await runDb(tester, () async {
      final food =
          (await db.categoriesDao.watchByType(CategoryType.expense).first)
              .first;
      final subs = (await db.subcategoriesDao
          .watchAllGrouped()
          .first)[food.id]!;
      int sub(String name) => subs.firstWhere((s) => s.name == name).id;
      final dao = db.transactionsDao;
      await dao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: sub('午餐'),
        date: DateTime(2026, 12, 1),
      );
      await dao.addExpense(
        amount: 280,
        accountId: 1,
        categoryId: food.id,
        subcategoryId: sub('晚餐'),
        date: DateTime(2026, 12, 1),
      );
      await dao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food.id,
        date: DateTime(2026, 12, 2),
      );
      final transport = (await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first)[1];
      await dao.addExpense(
        amount: 50,
        accountId: 1,
        categoryId: transport.id,
        date: DateTime(2026, 12, 2),
      );
    });
    await openStats(tester);
    await pumpUntilFound(tester, find.byKey(const Key('category-pie')));
    expect(find.byKey(const Key('subcategory-breakdown')), findsNothing);

    await tester.tap(find.widgetWithText(ListTile, '飲食'));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('subcategory-breakdown')),
    );
    final breakdown = find.byKey(const Key('subcategory-breakdown'));
    Finder inside(String text) =>
        find.descendant(of: breakdown, matching: find.text(text));
    expect(inside('飲食的子分類'), findsOneWidget);
    expect(inside('晚餐'), findsOneWidget);
    expect(inside('56.0%'), findsOneWidget); // 280 / 500
    expect(inside('未指定'), findsOneWidget);
    expect(
      tester.getTopLeft(inside('晚餐')).dy,
      lessThan(tester.getTopLeft(inside('午餐')).dy),
    );

    // 交通沒有用到子分類：不展開。
    await tester.tap(find.widgetWithText(ListTile, '交通'));
    await pumpUntilSettled(tester);
    expect(find.byKey(const Key('subcategory-breakdown')), findsNothing);
  });
}
