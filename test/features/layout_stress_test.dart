import 'dart:io';

import 'package:centsible/app.dart';
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:centsible/features/accounts/account_view_settings.dart';
import 'package:centsible/features/accounts/accounts_page.dart';
import 'package:centsible/features/more/appearance_settings.dart';
import 'package:centsible/features/more/backup_providers.dart';
import 'package:centsible/features/more/more_page.dart';
import 'package:centsible/features/recurring/recurring_page.dart';
import 'package:centsible/features/stats/report_tab.dart';
import 'package:centsible/features/stats/stats_period.dart';
import 'package:centsible/features/stats/trends_tab.dart';
import 'package:centsible/features/more/import_preview_page.dart';
import 'package:centsible/features/more/screenshot_import_page.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
import 'package:centsible/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../data/import/fixtures.dart';
import '../helpers.dart';

/// 版面壓力測試：最窄的手機、放大的系統字體、最大的金額。
///
/// 只要有任何元件超出畫面（overflow），Flutter 在測試裡就會回報錯誤，
/// 測試就會失敗，所以這裡不需要 expect：「順利跑完」就是通過。
void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('320 寬、字體 $scale 倍、每天都有最大金額', (tester) async {
      final db = createWidgetTestDb();
      addTearDown(db.close);
      await runDb(tester, () async {
        final food =
            (await db.categoriesDao.watchByType(CategoryType.expense).first)
                .first;
        final salary =
            (await db.categoriesDao.watchByType(CategoryType.income).first)
                .first;
        // 子分類名稱最長 20 個字。
        final longSub = await db.subcategoriesDao.createSubcategory(
          categoryId: food.id,
          name: '很長很長的子分類名稱用來測試版面會不會爆',
        );
        for (var d = 1; d <= 31; d++) {
          await db.transactionsDao.addExpense(
            amount: 999999999, // 表單最多 9 位數
            accountId: 1,
            categoryId: food.id,
            // 一半有子分類（列表標題變長），一半沒有（統計會出現「未指定」）。
            subcategoryId: d.isOdd ? longSub : null,
            date: DateTime(2026, 12, d),
          );
          await db.transactionsDao.addIncome(
            amount: 999999999,
            accountId: 2,
            categoryId: salary.id,
            date: DateTime(2026, 12, d),
          );
        }
        // 階段 12：從 2023 年起每月一筆最大金額，趨勢圖「全部」有 48 個月。
        for (var m = 0; m < 47; m++) {
          await db.transactionsDao.addExpense(
            amount: 999999999,
            accountId: 1,
            categoryId: food.id,
            date: DateTime(2023, 1 + m, 15),
          );
        }
        // 階段 11：名稱 30 個字、9 位數金額、到期要確認的固定收支（底部會出現提示）。
        await db.recurringDao.createRule(
          RecurringEntry(
            name: '很長的固定收支名稱' * 3 + '最長的',
            type: TransactionType.expense,
            amount: 999999999,
            accountId: 1,
            categoryId: food.id,
            subcategoryId: longSub,
            confirmFirst: true,
          ),
          Schedule(
            unit: RepeatUnit.month,
            interval: 12,
            day: 1,
            start: DateTime(2026, 12, 1),
          ),
          today: DateTime(2026, 12, 1),
        );
        // 階段 18：共 999 期的最大金額（總計卡片的金額很長）、總預算與分類預算（超支）。
        await db.recurringDao.createRule(
          RecurringEntry(
            name: '很長的分期付款名稱' * 3 + '最長的',
            type: TransactionType.expense,
            amount: 999999999,
            accountId: 1,
            categoryId: food.id,
          ),
          Schedule(
            unit: RepeatUnit.week,
            day: 7,
            start: DateTime(2026, 12, 1),
            totalCount: 999,
            paidBefore: 1,
          ),
          today: DateTime(2026, 12, 1),
        );
        await db.budgetsDao.setBudget(amount: 999999999);
        await db.budgetsDao.setBudget(categoryId: food.id, amount: 1);
        // 階段 19：名稱 20 個字、9 位數金額的常用範本；很長的備註（備註建議）。
        final firstAccount =
            (await db.accountsDao.watchBalances().first).first.account.id;
        for (var i = 0; i < 3; i++) {
          await db.templatesDao.createTemplate(
            name: '很長很長的範本名稱用來測試版面會不會爆$i',
            type: TransactionType.expense,
            amount: 999999999,
            accountId: firstAccount,
            categoryId: food.id,
          );
        }
        await db.transactionsDao.addEntry(
          type: TransactionType.expense,
          amount: 1,
          accountId: firstAccount,
          categoryId: food.id,
          date: DateTime(2026, 11, 1),
          note: '很長的備註' * 6,
        );
        // 階段 10：群組名稱 20 個字、帳戶名稱 30 個字的外幣帳戶、9 位數金額、不計入總資產。
        final longGroup = await db.accountGroupsDao.createGroup(
          name: '很長很長的群組名稱用來測試版面會不會爆',
          icon: 'epay',
        );
        await db.accountsDao.createAccount(
          name: '很長的外幣帳戶名稱' * 3 + '最長的',
          groupId: longGroup,
          currency: 'USD',
          exchangeRate: 32.123456,
          initialBalance: 99999999999, // US$999,999,999.99
          includeInTotal: false,
        );
      });

      final platform = FakeBackupPlatform();
      addTearDown(platform.dispose);

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            todayProvider.overrideWithValue(testToday),
            backupPlatformProvider.overrideWithValue(platform),
            // 備份過，但已經是很久以前：顯示最長的提醒文字。
            lastBackupStoreProvider.overrideWithValue(
              MemoryLastBackupStore(DateTime(2020, 1, 1)),
            ),
            accountViewStoreProvider.overrideWithValue(
              MemoryAccountViewStore(),
            ),
            // 字體最大的那一次用深色模式（階段 14），兩種配色都跑過一遍。
            initialThemeModeProvider.overrideWithValue(
              scale == 2.0 ? ThemeMode.dark : ThemeMode.light,
            ),
          ],
          child: const XiaoJiZhangApp(),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      // 列表檢視（IndexedStack 也會同時排版帳戶頁）
      await pumpUntilFound(tester, find.byTooltip('月曆檢視'));
      await pumpUntilSettled(tester);
      // 月曆檢視
      await tester.tap(find.byTooltip('月曆檢視'));
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey('day-2026-12-01')),
      );
      await pumpUntilSettled(tester);
      // 字體放大時月曆會超過一個畫面，捲到底讓下面的格子和紀錄也排版一次。
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -2000),
      );
      await pumpUntilSettled(tester);
      // 統計頁（捲到底，讓每日趨勢也排版）
      await tester.tap(find.text('統計'));
      await pumpUntilSettled(tester);
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await pumpUntilSettled(tester);
      // 統計：展開第一個分類的子分類明細
      await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.widgetWithText(ListTile, '飲食'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      // 底部有「等你確認」的提示時，可能蓋住這一列：捲到畫面最上面再點。
      await tester.ensureVisible(find.widgetWithText(ListTile, '飲食'));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(ListTile, '飲食'));
      await pumpUntilFound(
        tester,
        find.byKey(const Key('subcategory-breakdown')),
      );
      await pumpUntilSettled(tester);
      // 階段 12：統計的「趨勢」「報表」分頁，一路捲到底，每張圖都排版一次。
      Future<void> scrollThrough(Type page) async {
        final list = find
            .descendant(
              of: find.byType(page),
              matching: find.byType(Scrollable),
            )
            .first;
        for (var i = 0; i < 12; i++) {
          await tester.drag(list, const Offset(0, -400));
          await pumpUntilSettled(tester);
        }
        await tester.drag(list, const Offset(0, 20000));
        await pumpUntilSettled(tester);
      }

      await tester.tap(find.widgetWithText(Tab, '趨勢'));
      await pumpUntilSettled(tester);
      await scrollThrough(TrendsTab);
      // 「全部」：月份很多（從 2023 年起），圖表要能左右捲動
      await tester.tap(find.byKey(const Key('period-all')));
      await pumpUntilSettled(tester);
      await scrollThrough(TrendsTab);
      await tester.tap(find.widgetWithText(Tab, '報表'));
      await pumpUntilSettled(tester);
      // 跨年、頭尾不滿一個月的自訂期間：表格的月份名稱最長
      ProviderScope.containerOf(tester.element(find.byType(ReportTab)))
          .read(statsPeriodProvider.notifier)
          .set(
            StatsPeriod.custom(DateTime(2025, 11, 28), DateTime(2026, 12, 2)),
          );
      await pumpUntilSettled(tester);
      await scrollThrough(ReportTab);
      await tester.tap(find.byKey(const Key('period-last12')));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(Tab, '本月'));
      await pumpUntilSettled(tester);
      // 帳戶頁
      await tester.tap(find.text('帳戶'));
      await pumpUntilSettled(tester);
      // 外幣帳戶的表單
      final foreign = find.textContaining('很長的外幣帳戶名稱');
      await tester.scrollUntilVisible(
        foreign,
        200,
        scrollable: find
            .descendant(
              of: find.byType(AccountsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(foreign);
      await pumpUntilSettled(tester);
      // 字體 2 倍時名稱折成很多行，整列比畫面還高，點中心會點到畫面外。
      await tester.dragUntilVisible(
        foreign,
        find
            .descendant(
              of: find.byType(AccountsPage),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -50),
      );
      await tester.tapAt(tester.getTopLeft(foreign) + const Offset(4, 4));
      // 帳戶明細（階段 16）：最大金額、兩種期間都不能超出畫面。
      await pumpUntilFound(tester, find.byKey(const Key('edit-account')));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('全部紀錄'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('edit-account')));
      await pumpUntilFound(tester, find.text('編輯帳戶'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      // 管理群組
      await tester.tap(find.byTooltip('排列方式與群組'));
      await pumpUntilFound(tester, find.text('管理群組'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('管理群組'));
      await pumpUntilFound(tester, find.text('帳戶群組'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byTooltip('新增群組'));
      await pumpUntilFound(tester, find.byKey(const Key('group-name')));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('取消'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      // 更多 → 備份與還原（包含「復原到還原前」的卡片）
      await runDb(
        tester,
        () => File('${platform.workDir.path}/還原前的資料.db').writeAsString(''),
      );
      await tester.tap(find.text('更多'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('備份與還原'));
      // 字體 2 倍時，按鈕可能在畫面外還沒建立，改等標題列。
      await pumpUntilFound(tester, find.widgetWithText(AppBar, '備份與還原'));
      await pumpUntilSettled(tester);
      // 字體放大時，復原卡片在畫面下方，捲下去才會被建立。
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await pumpUntilFound(tester, find.byKey(const Key('undo-card')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      // 更多 → 固定收支：清單、表單、確認頁、建議頁
      await tester.scrollUntilVisible(
        find.text('固定收支'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(MorePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.text('固定收支'));
      await pumpUntilFound(tester, find.byTooltip('新增固定收支'));
      await pumpUntilSettled(tester);
      // 字體 2 倍時這一列很高，中間可能被新增按鈕蓋住，點左上角。
      // 上方有總計卡片，字體 2 倍時這一列可能還沒建出來，先捲到看得到。
      // id 1 是到期要確認的那一項（id 2 是共幾期的分期付款）。
      final tile = find.byKey(const ValueKey('recurring-1'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find
            .descendant(
              of: find.byType(RecurringPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(tile);
      await pumpUntilSettled(tester);
      await tester.tapAt(tester.getTopLeft(tile) + const Offset(4, 4));
      await pumpUntilFound(tester, find.text('編輯固定收支'));
      await pumpUntilSettled(tester);
      await tester.drag(
        find
            .descendant(
              of: find.byType(TransactionFormPage),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -6000),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      await tester.drag(
        find
            .descendant(
              of: find.byType(RecurringPage),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, 3000),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.text('1 筆到期，等你確認金額'));
      await pumpUntilFound(tester, find.text('確認固定收支'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      await tester.tap(find.byTooltip('從紀錄找出建議'));
      await pumpUntilFound(tester, find.text('可能的固定收支'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      // 階段 18：共幾期的那一項，表單的期數欄位。
      final installment = find.byKey(const ValueKey('recurring-2'));
      await tester.scrollUntilVisible(
        installment,
        200,
        scrollable: find
            .descendant(
              of: find.byType(RecurringPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(installment);
      await pumpUntilSettled(tester);
      await tester.tapAt(tester.getTopLeft(installment) + const Offset(4, 4));
      await pumpUntilFound(tester, find.text('編輯固定收支'));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('count-hint')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(TransactionFormPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      // 階段 18：預算設定頁
      await tester.scrollUntilVisible(
        find.text('預算'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(MorePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.text('預算'));
      await pumpUntilFound(tester, find.byKey(const Key('budget-total')));
      await pumpUntilSettled(tester);
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);

      // 記帳表單：分類和子分類的選項（從明細頁打開）
      await tester.tap(find.text('明細'));
      await pumpUntilSettled(tester);
      await tester.tap(find.byTooltip('新增紀錄'));
      await pumpUntilFound(tester, find.byKey(const Key('amount')));
      await pumpUntilSettled(tester);
      // 階段 19：算式和結果、計算機鍵盤、常用範本、全部分類、備註建議。
      await tester.enterText(find.byKey(const Key('amount')), '999999999÷3×2');
      await pumpUntilSettled(tester);
      expect(find.byKey(const Key('key-backspace')), findsOneWidget);
      expect(find.byKey(const Key('save-next')), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('category-more')));
      await pumpUntilSettled(tester);
      final formScroll = find.descendant(
        of: find.byKey(const Key('form-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('很長很長的子分類名稱用來測試版面會不會爆'),
        200,
        scrollable: formScroll.first,
      );
      await pumpUntilSettled(tester);
      await tapVisible(tester, find.byKey(const Key('note')));
      await pumpUntilFound(tester, find.byKey(const Key('note-suggestions')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);

      // 階段 20：搜尋分頁。每個篩選都設上最長的內容，篩選按鈕換行、結果有最大金額。
      await tester.tap(find.widgetWithText(NavigationDestination, '搜尋'));
      await pumpUntilFound(tester, find.byKey(const Key('search-hint')));
      await pumpUntilSettled(tester);
      Future<void> pick(String filter, List<Finder> rows) async {
        await tester.tap(find.byKey(Key('filter-$filter')));
        await pumpUntilSettled(tester);
        for (final row in rows) {
          await tester.scrollUntilVisible(
            row,
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await pumpUntilSettled(tester);
          await tester.tap(row);
          await tester.pump();
        }
        await tester.tap(find.byKey(const Key('pick-done')));
        await pumpUntilSettled(tester);
      }

      await pick('type', [
        find.byKey(const Key('pick-type-expense')),
        find.byKey(const Key('pick-type-income')),
      ]);
      await pick('account', [
        find.byKey(const Key('pick-account-1')),
        find.widgetWithText(CheckboxListTile, '很長的外幣帳戶名稱' * 3 + '最長的'),
      ]);
      // 階段 20.1：展開飲食，單獨勾最長的子分類（按鈕上顯示「飲食・很長…」）。
      await pick('category', [
        find.descendant(
          of: find.widgetWithText(CheckboxListTile, '飲食'),
          matching: find.byTooltip('展開子分類'),
        ),
        find.widgetWithText(CheckboxListTile, '很長很長的子分類名稱用來測試版面會不會爆'),
      ]);
      await tester.tap(find.byKey(const Key('filter-amount')));
      await pumpUntilSettled(tester);
      await tester.enterText(find.byKey(const Key('amount-min')), '1');
      await tester.enterText(find.byKey(const Key('amount-max')), '999999999');
      await tester.tap(find.byKey(const Key('amount-ok')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('filter-date')));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('date-thisYear')),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('date-thisYear')));
      await pumpUntilFound(tester, find.byKey(const Key('search-count')));
      await pumpUntilSettled(tester);
      await tester.enterText(find.byKey(const Key('search-field')), '沒有這個字zzz');
      await tester.pump(const Duration(milliseconds: 350));
      await pumpUntilFound(tester, find.byKey(const Key('search-empty')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('search-clear')));
      await pumpUntilFound(tester, find.byKey(const Key('search-count')));
      await pumpUntilSettled(tester);
      await tester.drag(
        find.byKey(const Key('search-count')),
        const Offset(0, -3000),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, '明細'));
      await pumpUntilSettled(tester);

      // 子分類管理頁
      await tester.tap(find.byTooltip('分類管理'));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, '飲食'));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(ListTile, '飲食'));
      await pumpUntilFound(
        tester,
        find.byKey(const Key('subcategories-entry')),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('subcategories-entry')));
      await pumpUntilFound(tester, find.text('飲食的子分類'));
      await pumpUntilSettled(tester);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
      await pumpUntilSettled(tester);
    });
  }

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('匯入畫面：320 寬、字體 $scale 倍、最長的名稱與金額', (tester) async {
      final db = createWidgetTestDb();
      addTearDown(db.close);
      final platform = FakeBackupPlatform();
      addTearDown(platform.dispose);

      // 帳戶名稱 30 個字、分類 20 個字、金額 9 位數、完全相同的紀錄、無法匯入的列。
      final account = '很長的帳戶名稱' * 4 + '最長';
      final category = '很長的分類名稱' * 2 + '再長一點點點';
      final row = cwRow(
        '2026/11/20',
        '支出',
        category,
        category,
        account,
        '999999999.0',
        note: '很長的備註' * 10,
      );
      final file = File('${platform.workDir.path}/${'很長的檔案名稱' * 6}.csv')
        ..writeAsStringSync(
          [
            cwHeader,
            row,
            row,
            ...cwTransfer('2026/11/19', account, '現金', '999999999.0'),
            cwRow('2026/11/18', '支出', '飲食', '早餐', '現金', 'abc'),
          ].join('\n'),
        );
      platform.fileToPick = file.path;

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            todayProvider.overrideWithValue(testToday),
            nowProvider.overrideWithValue(() => testNow),
            backupPlatformProvider.overrideWithValue(platform),
            lastBackupStoreProvider.overrideWithValue(
              MemoryLastBackupStore(DateTime(2020, 1, 1)),
            ),
            accountViewStoreProvider.overrideWithValue(
              MemoryAccountViewStore(),
            ),
          ],
          child: const XiaoJiZhangApp(),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      await pumpUntilFound(tester, find.text('更多'));
      await tester.tap(find.text('更多'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('匯入紀錄'));
      await pumpUntilFound(tester, find.widgetWithText(AppBar, '匯入紀錄'));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('import-pick')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('import-pick')));
      await pumpUntilFound(tester, find.byType(ImportPreviewPage));
      await pumpUntilSettled(tester);

      // 預覽：展開無法匯入的列，一路捲到底。
      final previewList = find
          .descendant(
            of: find.byType(ImportPreviewPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('import-problems')),
        200,
        scrollable: previewList,
      );
      await tester.tap(find.byKey(const Key('import-problems')));
      await pumpUntilSettled(tester);
      for (var i = 0; i < 6; i++) {
        await tester.drag(previewList, const Offset(0, -500));
        await pumpUntilSettled(tester);
      }

      // 匯入 → 結果頁
      await tester.tap(find.byKey(const Key('import-run')));
      await pumpUntilFound(tester, find.byType(AlertDialog));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(TextButton, '匯入'));
      await pumpUntilFound(tester, find.text('匯入完成'));
      await pumpUntilSettled(tester);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
      await pumpUntilSettled(tester);

      // 回到匯入頁：之前的匯入（很長的檔名）
      await tester.tap(find.widgetWithText(FilledButton, '完成'));
      await pumpUntilSettled(tester);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
      await pumpUntilFound(tester, find.text('撤銷'));
      await pumpUntilSettled(tester);

      // 明細：匯入的長名稱紀錄
      await tester.tap(find.byType(BackButton));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('明細'));
      await pumpUntilSettled(tester);
    });
  }

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('截圖匯入：320 寬、字體 $scale 倍、最長的帳戶名稱與備註', (tester) async {
      final db = createWidgetTestDb();
      addTearDown(db.close);
      final clipboard = MemoryClipboard();

      // 帳戶名稱 30 個字，手動記過一筆最大金額（會出現在「可能已經記過」）。
      final account = '很長的帳戶名稱' * 4 + '最長';
      await tester.runAsync(() async {
        final id = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(name: account, type: AccountType.credit),
            );
        final food = (await (db.select(
          db.categories,
        )..where((c) => c.name.equals('飲食'))).getSingle()).id;
        await db.transactionsDao.addExpense(
          amount: 999999999,
          accountId: id,
          categoryId: food,
          date: DateTime(2026, 11, 28),
          note: '很長的手動備註' * 8,
        );
      });

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            todayProvider.overrideWithValue(testToday),
            nowProvider.overrideWithValue(() => testNow),
            backupPlatformProvider.overrideWithValue(FakeBackupPlatform()),
            lastBackupStoreProvider.overrideWithValue(MemoryLastBackupStore()),
            accountViewStoreProvider.overrideWithValue(
              MemoryAccountViewStore(),
            ),
            clipboardProvider.overrideWithValue(clipboard),
          ],
          child: const XiaoJiZhangApp(),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      await pumpUntilFound(tester, find.text('更多'));
      await tester.tap(find.text('更多'));
      await pumpUntilSettled(tester);
      await tester.tap(find.text('截圖匯入'));
      await pumpUntilFound(tester, find.byType(ScreenshotImportPage));
      await pumpUntilSettled(tester);

      final page = find
          .descendant(
            of: find.byType(ScreenshotImportPage),
            matching: find.byType(Scrollable),
          )
          .first;
      // 字體 2 倍時隱私提醒很長，帳戶選單在畫面下方，先捲過去。
      await tester.scrollUntilVisible(
        find.byKey(const Key('shot-account')),
        200,
        scrollable: page,
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('shot-account')));
      await pumpUntilSettled(tester);
      await tester.tap(find.text(account).last);
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('shot-show-prompt')),
        200,
        scrollable: page,
      );
      await tester.ensureVisible(find.byKey(const Key('shot-show-prompt')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('shot-show-prompt')));
      await pumpUntilFound(tester, find.byKey(const Key('shot-prompt-text')));
      await pumpUntilSettled(tester);
      // 指令很長：對話框可以捲動，捲到底
      await tester.drag(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -3000),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.text('關閉'));
      await pumpUntilSettled(tester);

      final note = '很長的店名' * 10;
      clipboard.text =
          '```csv\n日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註\n'
          '11/28,支出,飲食,午餐,$account,,999999999,$note\n'
          '11/29,支出,其他雜項,,$account,,999999999,$note\n'
          '11/30,支出,飲食,,$account,,abc,\n'
          '```';
      await tester.scrollUntilVisible(
        find.byKey(const Key('shot-paste')),
        200,
        scrollable: page,
      );
      await tester.ensureVisible(find.byKey(const Key('shot-paste')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('shot-paste')));
      await pumpUntilSettled(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('shot-preview')),
        200,
        scrollable: page,
      );
      await tester.ensureVisible(find.byKey(const Key('shot-preview')));
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('shot-preview')));
      await pumpUntilFound(tester, find.byType(ImportPreviewPage));
      await pumpUntilSettled(tester);
      final previewList = find
          .descendant(
            of: find.byType(ImportPreviewPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.textContaining('可能已經記過'),
        200,
        scrollable: previewList,
      );
      await pumpUntilSettled(tester);
      for (var i = 0; i < 6; i++) {
        await tester.drag(previewList, const Offset(0, -500));
        await pumpUntilSettled(tester);
      }
    });
  }
}
