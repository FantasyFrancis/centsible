// 階段 17：iPad 和手機橫放的版面。
//
// 這些尺寸都超過 600 寬：導覽列在左邊、清單限制寬度置中、
// 統計和報表的內容左右並排。任何元件超出畫面（overflow）時測試會失敗。
import 'package:centsible/data/database.dart';
import 'package:centsible/features/common/adaptive.dart';
import 'package:centsible/features/records/records_page.dart';
import 'package:centsible/features/stats/report_tab.dart';
import 'package:centsible/features/stats/stats_widgets.dart';
import 'package:centsible/features/stats/trends_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<void> seed(WidgetTester tester) async {
    await runDb(tester, () async {
      final expense = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      for (var m = 0; m < 14; m++) {
        for (final (i, c) in expense.take(5).indexed) {
          await db.transactionsDao.addExpense(
            amount: 1000 * (i + 1) + m,
            accountId: 1,
            categoryId: c.id,
            date: DateTime(2025, 11 + m, 1 + i),
          );
        }
        await db.transactionsDao.addIncome(
          amount: 50000,
          accountId: 2,
          categoryId: income.first.id,
          date: DateTime(2025, 11 + m, 5),
        );
      }
    });
  }

  /// 兩個元件左右並排：第一個的右邊緣在第二個的左邊緣左側，而且頂端差不多高。
  void expectSideBySide(WidgetTester tester, Finder left, Finder right) {
    final a = tester.getRect(left);
    final b = tester.getRect(right);
    expect(a.right, lessThanOrEqualTo(b.left), reason: '$a 應該在 $b 左邊');
    expect(b.top, lessThan(a.bottom), reason: '$a 和 $b 應該並排而不是上下排');
  }

  /// 依序打開四個分頁和統計的三個分頁，每個都排版一次。
  Future<void> visitEverything(WidgetTester tester) async {
    await pumpUntilFound(tester, find.byType(NavigationRail));
    expect(find.byType(NavigationBar), findsNothing);

    for (final page in ['統計', '帳戶', '更多', '明細']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text(page),
        ),
      );
      await pumpUntilSettled(tester);
    }
    await tester.tap(find.byTooltip('月曆檢視'));
    await pumpUntilSettled(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('統計'),
      ),
    );
    await pumpUntilSettled(tester);
    for (final tab in ['趨勢', '報表', '本月']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await pumpUntilSettled(tester);
    }
  }

  for (final (name, size) in [
    ('iPad 直放', const Size(768, 1024)),
    ('iPad 橫放', const Size(1366, 1024)),
  ]) {
    testWidgets('$name：左側導覽列、統計和報表左右並排', (tester) async {
      await seed(tester);
      await pumpApp(tester, db, size: size);
      await visitEverything(tester);

      // 本月：圓餅圖在左、分類排行（第一名）在右。
      await pumpUntilFound(tester, find.byKey(const Key('category-pie')));
      expectSideBySide(
        tester,
        find.byKey(const Key('category-pie')),
        find.byType(CategoryLegendTile).first,
      );

      // 報表：每月明細在左、分類排行在右。
      await tester.tap(find.widgetWithText(Tab, '報表'));
      await pumpUntilSettled(tester);
      expectSideBySide(
        tester,
        find.byKey(const Key('report-income')),
        find.byKey(const Key('report-type')),
      );

      // 趨勢的圖表用滿寬度：比清單的最大寬度還寬（橫放時）。
      await tester.tap(find.widgetWithText(Tab, '趨勢'));
      await pumpUntilSettled(tester);
      final trends = tester.getRect(find.byType(TrendsTab));
      expect(trends.width, greaterThan(size.width - 100));

      // 明細清單限制寬度、置中。
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('明細'),
        ),
      );
      await pumpUntilSettled(tester);
      final records = tester.getRect(
        find
            .descendant(
              of: find.descendant(
                of: find.byType(RecordsPage),
                matching: find.byType(ReadableWidth),
              ),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(records.width, lessThanOrEqualTo(readableMaxWidth));
    });
  }

  testWidgets('手機橫放、字體 2 倍：左側導覽列放得下', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await seed(tester);
    await pumpApp(tester, db, size: const Size(844, 390));
    await visitEverything(tester);
  });

  testWidgets('報表在窄螢幕仍是上下排', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byType(NavigationBar));
    expect(find.byType(NavigationRail), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(Tab, '報表'));
    await pumpUntilSettled(tester);
    expect(find.byType(ReportTab), findsOneWidget);
    final income = tester.getRect(find.byKey(const Key('report-income')));
    final type = tester.getRect(find.byKey(const Key('report-type')));
    expect(type.top, greaterThan(income.bottom));
  });

  testWidgets('轉向時分頁的狀態還在（統計停在報表）', (tester) async {
    await seed(tester);
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byType(NavigationBar));
    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(Tab, '報表'));
    await pumpUntilSettled(tester);

    // 轉成橫的：導覽列換到左邊，報表還是選著的。
    tester.view.physicalSize = const Size(860, 400);
    await pumpUntilSettled(tester);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(ReportTab), findsOneWidget);

    // 轉回直的。
    tester.view.physicalSize = const Size(400, 860);
    await pumpUntilSettled(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(ReportTab), findsOneWidget);
  });
}
