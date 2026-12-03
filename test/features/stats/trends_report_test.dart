// 階段 12：統計的「趨勢」和「報表」分頁。
import 'package:centsible/data/database.dart';
import 'package:centsible/features/accounts/account_view_settings.dart';
import 'package:centsible/features/common/month_switcher.dart';
import 'package:centsible/features/stats/chart_axis.dart';
import 'package:centsible/features/stats/report_tab.dart';
import 'package:centsible/features/stats/stats_period.dart';
import 'package:centsible/features/stats/trends_tab.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  /// 今天是 2026-12-02。
  /// 支出（現金）：飲食 9/10 300、10/10 600、11/10 900、12/1 100；交通 11/15 200；
  ///              2025/6/1 娛樂 1,000。
  /// 收入（銀行）：10/25、11/25 各 30,000。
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
      await spend(300, '飲食', DateTime(2026, 9, 10));
      await spend(600, '飲食', DateTime(2026, 10, 10));
      await spend(900, '飲食', DateTime(2026, 11, 10));
      await spend(100, '飲食', DateTime(2026, 12, 1));
      await spend(200, '交通', DateTime(2026, 11, 15));
      await spend(1000, '娛樂', DateTime(2025, 6, 1));
      for (final month in [10, 11]) {
        await dao.addIncome(
          amount: 30000,
          accountId: 2,
          categoryId: id(income, '主動收入'),
          date: DateTime(2026, month, 25),
        );
      }
    });
  }

  Future<void> openTab(
    WidgetTester tester,
    String tab, {
    MemoryAccountViewStore? accountView,
  }) async {
    await pumpApp(tester, db, accountView: accountView);
    await pumpUntilFound(tester, find.text('明細'));
    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilFound(tester, find.widgetWithText(Tab, tab));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(Tab, tab));
    await pumpUntilFound(tester, find.byKey(const Key('period-range')));
    await pumpUntilSettled(tester);
  }

  Finder scrollableOf(Type page) => find
      .descendant(of: find.byType(page), matching: find.byType(Scrollable))
      .first;

  Future<void> scrollTo(WidgetTester tester, Finder target, Type page) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: scrollableOf(page),
    );
    await pumpUntilSettled(tester);
  }

  String text(WidgetTester tester, Key key) {
    final widget = tester.widget(find.byKey(key));
    return widget is Text ? widget.data ?? widget.textSpan!.toPlainText() : '';
  }

  testWidgets('趨勢：平均不含還沒過完的這個月；淨資產算到今天', (tester) async {
    await seed(tester);
    await openTab(tester, '趨勢');

    expect(text(tester, const Key('period-range')), '2026年1月 – 12月');
    // 1～11 月共 11 個月：收入 60,000 / 11、支出 2,000 / 11
    expect(
      text(tester, const Key('trend-caption')),
      '平均每月：收入 \$5,455・支出 \$182・存下 \$5,273',
    );
    expect(find.textContaining('平均不含還沒過完的月份'), findsOneWidget);

    await scrollTo(
      tester,
      find.byKey(const Key('net-worth-caption')),
      TrendsTab,
    );
    // 現金 -3,100（含 2025 年的 1,000）、銀行 60,000
    expect(
      text(tester, const Key('net-worth-caption')),
      '2026年12月2日：淨資產 \$56,900',
    );
    expect(find.text('資產 \$60,000・負債 -\$3,100'), findsOneWidget);
  });

  testWidgets('圖表：縱軸固定在左邊不跟著捲；點長條浮出數值；單一分類每根都標數值', (tester) async {
    await seed(tester);
    await openTab(tester, '趨勢');

    // 收支趨勢：最高 30,000，存下最低 -300 → 刻度 -1萬、0、1萬、2萬、3萬
    final axis = find.byKey(const Key('chart-axis')).first;
    for (final label in ['-1萬', '0', '1萬', '2萬', '3萬']) {
      expect(
        find.descendant(of: axis, matching: find.text(label)),
        findsOneWidget,
      );
    }
    BarChart trend() =>
        tester.widget<BarChart>(find.byKey(const Key('trend-bars')));
    expect(trend().data.maxY, 30000);
    expect(trend().data.minY, -10000);
    expect(trend().data.titlesData.leftTitles.sideTitles.showTitles, isFalse);

    // 12 個月比螢幕寬：圖表往右滑看更早的月份，縱軸的位置不變
    final top = tester.getCenter(
      find.descendant(of: axis, matching: find.text('3萬')),
    );
    await tester.drag(
      find.byKey(const Key('chart-scroll')).first,
      const Offset(300, 0),
    );
    await pumpUntilSettled(tester);
    expect(
      tester.getCenter(find.descendant(of: axis, matching: find.text('3萬'))),
      top,
    );
    await tester.drag(
      find.byKey(const Key('chart-scroll')).first,
      const Offset(-300, 0),
    );
    await pumpUntilSettled(tester);

    // 點 12 月（最右邊）的長條：那一組浮出提示框，其他的沒有
    final state = tester.state<TrendsTabState>(find.byType(TrendsTab));
    final countsBefore = state.computeCounts;
    final rect = tester.getRect(find.byKey(const Key('trend-bars')));
    await tester.tapAt(Offset(rect.right - 20, rect.center.dy));
    await pumpUntilSettled(tester);
    // 階段 14 效能：點長條只改了選到哪一根，四張圖的資料都不重算
    expect(state.computeCounts, countsBefore);
    final groups = trend().data.barGroups;
    expect(groups[11].showingTooltipIndicators, [0]);
    expect(groups[10].showingTooltipIndicators, isEmpty);
    expect(text(tester, const Key('trend-caption')), startsWith('2026年12月：'));

    // 單一分類（飲食）：有金額的月份都標數值
    await scrollTo(
      tester,
      find.byKey(const Key('category-trend-bars')),
      TrendsTab,
    );
    final category = tester
        .widget<BarChart>(find.byKey(const Key('category-trend-bars')))
        .data
        .barGroups;
    expect(
      [
        for (final g in category)
          if (g.showingTooltipIndicators.isNotEmpty) g.x,
      ],
      [8, 9, 10, 11], // 9～12 月
    );
  });

  testWidgets('隱藏金額時，淨資產的縱軸不顯示數字', (tester) async {
    await seed(tester);
    await openTab(
      tester,
      '趨勢',
      accountView: MemoryAccountViewStore(
        const AccountViewSettings(hideAmounts: true),
      ),
    );
    await scrollTo(tester, find.byKey(const Key('net-worth-chart')), TrendsTab);
    final axis = tester.widget<ChartWithAxis>(
      find.ancestor(
        of: find.byKey(const Key('net-worth-chart')),
        matching: find.byType(ChartWithAxis),
      ),
    );
    expect(axis.hideLabels, isTrue);
    expect(axis.scale.max, greaterThan(0)); // 格線照畫
  });

  testWidgets('分類比較：跟前 3 個月平均比、跟上個月比；點分類看它的趨勢', (tester) async {
    await seed(tester);
    await openTab(tester, '趨勢');
    await scrollTo(tester, find.byKey(const Key('compare-base')), TrendsTab);

    // 12 月飲食 100，前 3 個月平均 (300 + 600 + 900) / 3 = 600
    final foodChange = find.textContaining('這個月 \$100・前 3 個月平均 \$600');
    expect(foodChange, findsOneWidget);
    expect(find.textContaining('-\$500（-83%）'), findsOneWidget);

    await tester.tap(find.text('跟上個月比'));
    await pumpUntilSettled(tester);
    expect(find.textContaining('這個月 \$100・上個月 \$900'), findsOneWidget);

    // 換成比較 11 月：交通是新出現的
    await tester.tap(find.byKey(const Key('compare-month')));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('2026年11月').last);
    await pumpUntilSettled(tester);
    expect(find.textContaining('+\$200（新出現）'), findsOneWidget);

    // 點交通 → 單一分類的趨勢換成交通
    await tester.tap(find.textContaining('+\$200（新出現）'));
    await pumpUntilSettled(tester);
    await scrollTo(
      tester,
      find.byKey(const Key('category-trend-caption')),
      TrendsTab,
    );
    expect(
      text(tester, const Key('category-trend-caption')),
      '平均每月 \$18・最高 2026年11月 \$200',
    );
  });

  testWidgets('隱藏金額時，淨資產也隱藏', (tester) async {
    await seed(tester);
    await openTab(
      tester,
      '趨勢',
      accountView: MemoryAccountViewStore(
        const AccountViewSettings(hideAmounts: true),
      ),
    );
    await scrollTo(
      tester,
      find.byKey(const Key('net-worth-caption')),
      TrendsTab,
    );
    expect(
      text(tester, const Key('net-worth-caption')),
      '2026年12月2日：淨資產 $hiddenAmount',
    );
  });

  testWidgets('報表：近 12 個月的合計；點某個月跳到「本月」', (tester) async {
    await seed(tester);
    await openTab(tester, '報表');

    expect(
      find.descendant(
        of: find.byKey(const Key('report-income')),
        matching: find.textContaining('60,000'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('report-expense')),
        matching: find.textContaining('2,100'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('report-rate')),
        matching: find.text('96.5%'),
      ),
      findsOneWidget,
    );

    // 11 月是第 11 列
    final november = find.byKey(const ValueKey('report-row-10'));
    await scrollTo(tester, november, ReportTab);
    await tester.tap(november);
    await pumpUntilFound(tester, find.byType(MonthSwitcher));
    await pumpUntilSettled(tester);
    expect(find.text('2026年11月'), findsOneWidget);
    expect(find.byKey(const Key('category-pie')), findsOneWidget);
  });

  testWidgets('報表：選某一年；分類排行可以展開子分類', (tester) async {
    await seed(tester);
    await openTab(tester, '報表');

    await tester.tap(find.byKey(const Key('period-year')));
    await pumpUntilFound(tester, find.byKey(const ValueKey('year-2025')));
    await pumpUntilSettled(tester);
    // 只列有紀錄的年份到今年
    expect(find.byKey(const ValueKey('year-2024')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('year-2025')));
    await pumpUntilSettled(tester);
    expect(text(tester, const Key('period-range')), '2025年');
    expect(find.text('2025 年'), findsOneWidget); // 選項上顯示選了哪一年
    expect(
      find.descendant(
        of: find.byKey(const Key('report-expense')),
        matching: find.textContaining('1,000'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('report-rate')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    await scrollTo(tester, find.widgetWithText(ListTile, '娛樂'), ReportTab);
    expect(find.widgetWithText(ListTile, '娛樂'), findsOneWidget);
  });

  testWidgets('報表：自訂期間到某一天，頭尾的月份不滿一個月', (tester) async {
    await seed(tester);
    await openTab(tester, '報表');

    // 用內建的日期區間選擇器：直接按確定（沿用目前的期間）
    await tester.tap(find.byKey(const Key('period-custom')));
    await pumpUntilFound(tester, find.text('確定'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('確定'));
    await pumpUntilSettled(tester);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('period-custom')))
          .selected,
      isTrue,
    );

    // 10/5 到 11/12
    ProviderScope.containerOf(tester.element(find.byType(ReportTab)))
        .read(statsPeriodProvider.notifier)
        .set(StatsPeriod.custom(DateTime(2026, 10, 5), DateTime(2026, 11, 12)));
    await pumpUntilSettled(tester);
    expect(text(tester, const Key('period-range')), '2026年10月5日 – 11月12日');
    expect(find.text('2026/10/5–10/31'), findsOneWidget);
    expect(find.text('2026/11/1–11/12'), findsOneWidget);
    // 支出：10/10 600 + 11/10 900；收入只有 10/25（11/25 在期間外）
    expect(
      find.descendant(
        of: find.byKey(const Key('report-expense')),
        matching: find.textContaining('1,500'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('report-income')),
        matching: find.textContaining('30,000'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('還沒有紀錄時', (tester) async {
    await openTab(tester, '趨勢');
    expect(find.text('還沒有紀錄'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, '報表'));
    await pumpUntilSettled(tester);
    await scrollTo(tester, find.text('這段期間沒有支出紀錄'), ReportTab);
    expect(find.text('這段期間沒有支出紀錄'), findsOneWidget);
  });
}
