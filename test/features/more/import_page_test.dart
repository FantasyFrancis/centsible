import 'dart:io';

import 'package:centsible/data/database.dart';
import 'package:centsible/features/more/import_page.dart';
import 'package:centsible/features/more/import_preview_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/import/fixtures.dart';
import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  late FakeBackupPlatform platform;

  setUp(() {
    db = createWidgetTestDb();
    platform = FakeBackupPlatform();
  });
  tearDown(() async {
    await db.close();
    platform.dispose();
  });

  /// 在暫存資料夾放一個檔案，讓「選擇檔案」選到它。
  void pickable(String name, String content) {
    final file = File('${platform.workDir.path}/$name')
      ..writeAsStringSync(content);
    platform.fileToPick = file.path;
  }

  Future<void> openImportPage(WidgetTester tester) async {
    await pumpApp(tester, db, platform: platform);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilFound(tester, find.text('匯入紀錄'));
    await tester.tap(find.text('匯入紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('import-pick')));
    await pumpUntilSettled(tester);
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('import-pick')));
    await pumpUntil(
      tester,
      () =>
          find.byType(ImportPreviewPage).evaluate().isNotEmpty ||
          find.byType(AlertDialog).evaluate().isNotEmpty,
      description: '預覽或錯誤訊息',
    );
    await pumpUntilSettled(tester);
  }

  final previewPage = find.byType(ImportPreviewPage);
  Finder runButton(String label) => find.widgetWithText(FilledButton, label);

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find
          .descendant(of: previewPage, matching: find.byType(Scrollable))
          .first,
    );
    await pumpUntilSettled(tester);
  }

  testWidgets('完整流程：預覽 → 調整 → 匯入 → 對帳 → 撤銷', (tester) async {
    pickable('cwmoney.csv', cwSample());
    await openImportPage(tester);
    await pick(tester);

    // 摘要
    expect(find.text('cwmoney.csv'), findsOneWidget);
    expect(find.text('格式：記帳 App 匯出檔'), findsOneWidget);
    expect(find.text('期間：2026-10-29 ～ 2026-11-20'), findsOneWidget);
    expect(find.text('支出 6 筆、收入 1 筆、轉帳 2 筆'), findsOneWidget);
    expect(find.text('轉帳的 0 元手續費 1 列，不用匯入'), findsOneWidget);
    expect(find.text('外幣 1 列：帳戶設成外幣就用原始金額，否則用換算後的台幣'), findsOneWidget);
    expect(runButton('匯入 9 筆'), findsOneWidget);

    // 無法匯入的列
    await tester.tap(find.text('無法匯入的列（2）'));
    await pumpUntilFound(tester, find.text('看不懂金額'));
    expect(find.text('第 14 列'), findsOneWidget);

    // 完全相同的紀錄：少匯入一筆
    await scrollTo(tester, find.text('完全相同的紀錄（1 組）'));
    expect(find.text('匯入 2 筆（共 2 筆）'), findsOneWidget);
    await tester.tap(find.byTooltip('少匯入一筆'));
    await tester.pump();
    expect(find.text('匯入 1 筆（共 2 筆）'), findsOneWidget);
    expect(runButton('匯入 8 筆'), findsOneWidget);

    // 分類
    await scrollTo(tester, find.text('新的支出分類'));
    expect(find.text('寵物'), findsOneWidget);

    // 帳戶：填目前餘額
    final balance = find.byKey(const ValueKey('balance-數位帳戶'));
    await scrollTo(tester, balance);
    await tester.enterText(balance, '12,000');
    await tester.pump();

    await tester.tap(runButton('匯入 8 筆'));
    await pumpUntilFound(tester, find.text('匯入 8 筆紀錄？'));
    expect(find.textContaining('會新建 3 個帳戶。'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntilFound(tester, find.text('匯入完成'));
    await pumpUntilSettled(tester);

    expect(find.textContaining('已匯入 8 筆紀錄。'), findsOneWidget);
    expect(find.text('2026-11'), findsOneWidget);
    expect(find.text('支出 \$135　收入 \$50,000'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '數位帳戶'),
        matching: find.text('\$12,000'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(FilledButton, '完成'));
    await pumpUntilFound(tester, find.text('之前的匯入'));
    expect(find.text('2026-12-02 15:30・記帳 App 匯出檔・8 筆'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '撤銷'));
    await pumpUntilFound(tester, find.text('撤銷這次匯入？'));
    expect(find.textContaining('會刪除這次匯入的 8 筆紀錄'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '撤銷').last);
    await pumpUntilFound(tester, find.text('已撤銷，刪除 8 筆紀錄'));
    await pumpUntilGone(tester, find.text('之前的匯入'));
    expect(await runDb(tester, () => db.transactionsDao.allDetails()), isEmpty);
  });

  testWidgets('匯入的紀錄出現在明細，顯示「飲食・午餐」', (tester) async {
    pickable(
      'a.csv',
      [
        cwHeader,
        cwRow('2026/12/01', '支出', '飲食', '午餐', '現金', '150.0', note: '便當'),
      ].join('\n'),
    );
    await openImportPage(tester);
    await pick(tester);
    await tester.tap(runButton('匯入 1 筆'));
    await pumpUntilFound(tester, find.text('匯入 1 筆紀錄？'));
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntilFound(tester, find.text('匯入完成'));
    await tester.tap(find.widgetWithText(FilledButton, '完成'));
    await pumpUntilFound(tester, find.text('之前的匯入'));

    await pumpUntilSettled(tester);
    await tester.tap(find.byType(BackButton));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, '明細'));
    await pumpUntilFound(tester, find.text('飲食・午餐'));
  });

  testWidgets('目前餘額格式不對：顯示錯誤，不會匯入', (tester) async {
    pickable(
      'a.csv',
      [
        cwHeader,
        cwRow('2026/12/01', '支出', '飲食', '午餐', '銀行', '150.0'),
      ].join('\n'),
    );
    await openImportPage(tester);
    await pick(tester);
    await tester.enterText(find.byKey(const ValueKey('balance-銀行')), '-');
    await tester.tap(runButton('匯入 1 筆'));
    await pumpUntilFound(tester, find.text('請輸入整數，例如 12000 或 -3500'));
    expect(find.text('匯入 1 筆紀錄？'), findsNothing);
  });

  testWidgets('同一個檔案匯入第二次：沒有新的紀錄', (tester) async {
    pickable('cwmoney.csv', cwSample());
    await openImportPage(tester);
    await pick(tester);
    await tester.tap(runButton('匯入 9 筆'));
    await pumpUntilFound(tester, find.text('匯入 9 筆紀錄？'));
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntilFound(tester, find.text('匯入完成'));
    await tester.tap(find.widgetWithText(FilledButton, '完成'));
    await pumpUntilFound(tester, find.text('之前的匯入'));
    await pumpUntilSettled(tester);

    await pick(tester);
    expect(find.text('沒有新的紀錄'), findsOneWidget);
    expect(find.text('這個檔案的 9 筆紀錄之前都匯入過了。'), findsOneWidget);
  });

  testWidgets('看不懂的檔案：說明支援的格式', (tester) async {
    pickable('bank.csv', 'Date,Amount\n2026-12-01,100\n');
    await openImportPage(tester);
    await pick(tester);
    expect(find.text('無法匯入'), findsOneWidget);
    expect(find.textContaining('看不懂這個檔案的格式'), findsOneWidget);
  });

  testWidgets('不是文字檔', (tester) async {
    final file = File('${platform.workDir.path}/photo.jpg')
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 0xC3, 0x28]);
    platform.fileToPick = file.path;
    await openImportPage(tester);
    await pick(tester);
    expect(find.textContaining('不是 UTF-8 編碼的文字檔'), findsOneWidget);
  });

  testWidgets('取消選檔案：什麼都不會發生', (tester) async {
    platform.fileToPick = null;
    await openImportPage(tester);
    await tester.tap(find.byKey(const Key('import-pick')));
    await pumpUntilSettled(tester);
    expect(find.byType(ImportPreviewPage), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ImportPage), findsOneWidget);
  });

  testWidgets('外幣帳戶：選幣別、填匯率；撤銷時可以保留帳戶', (tester) async {
    pickable(
      'a.csv',
      [
        cwHeader,
        cwRow(
          '2026/12/01',
          '支出',
          '飲食',
          '午餐',
          '日幣帳戶',
          '1480.0',
          subtotal: '310.8',
          rate: '0.21',
        ),
      ].join('\n'),
    );
    await openImportPage(tester);
    await pick(tester);

    final currency = find.byKey(const ValueKey('currency-日幣帳戶'));
    await scrollTo(tester, currency);
    await tester.tap(currency);
    await pumpUntilFound(tester, find.text('日圓（JPY）'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('日圓（JPY）').last);
    await pumpUntilSettled(tester);

    // 沒填匯率不能匯入
    await tester.tap(runButton('匯入 1 筆'));
    await pumpUntilFound(tester, find.text('請輸入大於 0 的匯率'));

    final rate = find.byKey(const ValueKey('rate-日幣帳戶'));
    await tester.enterText(rate, '0.21');
    final balance = find.byKey(const ValueKey('balance-日幣帳戶'));
    await scrollTo(tester, balance);
    await tester.enterText(balance, '8520');
    await tester.pump();

    await tester.tap(runButton('匯入 1 筆'));
    await pumpUntilFound(tester, find.text('匯入 1 筆紀錄？'));
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntilFound(tester, find.text('匯入完成'));
    await pumpUntilSettled(tester);
    expect(find.text('¥8,520'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '完成'));
    await pumpUntilFound(tester, find.text('之前的匯入'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '撤銷'));
    await pumpUntilFound(tester, find.text('撤銷這次匯入？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('undo-keep-accounts')));
    await tester.pump();
    expect(find.textContaining('帳戶全部保留'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '撤銷').last);
    await pumpUntilFound(tester, find.text('已撤銷，刪除 1 筆紀錄'));

    final accounts = await runDb(
      tester,
      () => db.accountsDao.watchBalances().first,
    );
    final yen = accounts.firstWhere((a) => a.account.name == '日幣帳戶');
    expect(yen.account.currency, 'JPY');
    expect(yen.account.exchangeRate, 0.21);
    // 期初餘額保留：¥8,520 + ¥1,480
    expect(yen.balance, 1000000);
  });
}
