// 階段 13：截圖匯入的畫面。複製指令 → 貼上 AI 的回覆 → 預覽（可能已經記過）→ 匯入。
import 'package:centsible/data/database.dart';
import 'package:centsible/features/more/import_preview_page.dart';
import 'package:centsible/features/more/screenshot_import_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  late MemoryClipboard clipboard;
  setUp(() {
    db = createWidgetTestDb();
    clipboard = MemoryClipboard();
  });
  tearDown(() => db.close());

  const header = '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註';

  Future<void> openPage(WidgetTester tester) async {
    await pumpApp(tester, db, clipboard: clipboard);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilFound(tester, find.text('截圖匯入'));
    await tester.tap(find.text('截圖匯入'));
    await pumpUntilFound(tester, find.byKey(const Key('shot-copy')));
    await pumpUntilSettled(tester);
  }

  Future<void> chooseAccount(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const Key('shot-account')));
    await pumpUntilSettled(tester);
    await tester.tap(find.text(name).last);
    await pumpUntilSettled(tester);
  }

  Future<void> pasteAndPreview(WidgetTester tester, String reply) async {
    clipboard.text = reply;
    await scrollToAndTap(
      tester,
      find.byKey(const Key('shot-paste')),
      page: find.byType(ScreenshotImportPage),
    );
    await pumpUntilSettled(tester);
    await scrollToAndTap(
      tester,
      find.byKey(const Key('shot-preview')),
      page: find.byType(ScreenshotImportPage),
    );
    await pumpUntil(
      tester,
      () =>
          find.byType(ImportPreviewPage).evaluate().isNotEmpty ||
          find.byType(AlertDialog).evaluate().isNotEmpty,
      description: '預覽或錯誤訊息',
    );
    await pumpUntilSettled(tester);
  }

  bool enabled(WidgetTester tester, Key key) =>
      tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

  testWidgets('複製指令：先選帳戶；指令裡有帳戶和分類', (tester) async {
    await openPage(tester);
    expect(find.byKey(const Key('shot-privacy')), findsOneWidget);
    expect(enabled(tester, const Key('shot-copy')), isFalse);

    await chooseAccount(tester, '銀行');
    expect(enabled(tester, const Key('shot-copy')), isTrue);
    await tester.tap(find.byKey(const Key('shot-copy')));
    await pumpUntilFound(tester, find.textContaining('已複製指令'));
    expect(clipboard.text, contains('帳戶一律寫「銀行」'));
    expect(clipboard.text, contains('- 飲食：午餐、晚餐'));
    expect(clipboard.text, contains('- 意外收入'));
    expect(clipboard.text, contains('【我的其他帳戶】\n- 現金'));

    // 看指令內容
    await tester.tap(find.byKey(const Key('shot-show-prompt')));
    await pumpUntilFound(tester, find.byKey(const Key('shot-prompt-text')));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('關閉'));
    await pumpUntilSettled(tester);
  });

  testWidgets('貼上回覆 → 可能已經記過預設不匯入、可以勾回來 → 匯入', (tester) async {
    // 手動記過一筆 11/28 現金 120
    await runDb(tester, () async {
      final food = (await (db.select(
        db.categories,
      )..where((c) => c.name.equals('飲食'))).getSingle()).id;
      await db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: food,
        date: DateTime(2026, 11, 28),
        note: '便當',
      );
    });
    await openPage(tester);
    await chooseAccount(tester, '現金');
    expect(enabled(tester, const Key('shot-preview')), isFalse);

    await pasteAndPreview(
      tester,
      '以下是 CSV：\n```csv\n$header\n'
      '11/28,支出,飲食,午餐,現金,,120,好吃便當\n'
      '11/29,支出,交通,捷運,現金,,"NT\$1,000",儲值\n'
      '11/30,收入,意外收入,,現金,,300,退款：某某商店\n'
      '```\n略過了一筆看不清楚的。',
    );
    expect(find.byType(ImportPreviewPage), findsOneWidget);
    expect(find.text('截圖：現金'), findsOneWidget);
    expect(find.text('格式：截圖匯入'), findsOneWidget);
    expect(find.text('可能已經記過（1 筆）'), findsOneWidget);
    expect(find.textContaining('現有：飲食・便當'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '匯入 2 筆'), findsOneWidget);

    await tester.tap(find.byType(CheckboxListTile));
    await pumpUntilSettled(tester);
    expect(find.widgetWithText(FilledButton, '匯入 3 筆'), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile));
    await pumpUntilSettled(tester);

    await tester.tap(find.widgetWithText(FilledButton, '匯入 2 筆'));
    await pumpUntilFound(tester, find.text('匯入 2 筆紀錄？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntil(
      tester,
      () => find.byType(ImportPreviewPage).evaluate().isEmpty,
      description: '結果頁',
    );
    await pumpUntilSettled(tester);

    final count = await runDb(
      tester,
      () => db
          .customSelect('SELECT COUNT(*) AS n FROM transactions')
          .getSingle()
          .then((r) => r.read<int>('n')),
    );
    expect(count, 3); // 手動的 1 筆 + 匯入的 2 筆
    final notes = await runDb(tester, () => db.select(db.transactions).get());
    expect(notes.map((t) => t.note), containsAll(['便當', '儲值', '退款：某某商店']));
  });

  testWidgets('AI 沒有照格式回覆：說明原因', (tester) async {
    await openPage(tester);
    await pasteAndPreview(tester, '抱歉，我無法讀取這張圖片。');
    expect(find.text('無法匯入'), findsOneWidget);
    expect(find.textContaining('找不到標題列'), findsOneWidget);
  });

  testWidgets('剪貼簿是空的', (tester) async {
    await openPage(tester);
    await scrollToAndTap(
      tester,
      find.byKey(const Key('shot-paste')),
      page: find.byType(ScreenshotImportPage),
    );
    await pumpUntilFound(tester, find.text('剪貼簿裡沒有文字'));
  });

  testWidgets('匯入頁也可以進到截圖匯入', (tester) async {
    await pumpApp(tester, db, clipboard: clipboard);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilFound(tester, find.text('匯入紀錄'));
    await tester.tap(find.text('匯入紀錄'));
    await pumpUntilFound(tester, find.byKey(const Key('import-screenshot')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('import-screenshot')));
    await pumpUntilFound(tester, find.byType(ScreenshotImportPage));
  });

  // 階段 16：轉帳對應到自己的帳戶。
  testWidgets('指令附上帳戶填的帳號末碼', (tester) async {
    await runDb(tester, () => db.accountAliasesDao.setForAccount(1, ['1234']));
    await openPage(tester);
    await chooseAccount(tester, '銀行');
    await tester.tap(find.byKey(const Key('shot-copy')));
    await pumpUntilSettled(tester);
    expect(clipboard.text, contains('- 現金（帳號末碼或識別文字：1234）'));
  });

  testWidgets('預覽：截圖上的帳號選成自己的帳戶、轉給房東選不是我的帳戶 → 匯入後記住', (tester) async {
    await openPage(tester);
    await chooseAccount(tester, '銀行');
    await pasteAndPreview(
      tester,
      '```csv\n$header\n'
      '11/28,轉帳,,,銀行,822-****5678,3000,提款\n'
      '11/29,轉帳,,,銀行,房東 700-5566,15000,房租\n'
      '```',
    );
    expect(find.text('帳戶對應（2）'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '匯入 2 筆'), findsOneWidget);

    Future<void> choose(String name, String option) async {
      final field = find.byKey(ValueKey('map-target-$name'));
      await tester.ensureVisible(field);
      await pumpUntilSettled(tester);
      await tester.tap(field);
      await pumpUntilSettled(tester);
      await tester.tap(find.text(option).last);
      await pumpUntilSettled(tester);
    }

    await choose('822-****5678', '我的「現金」');
    await choose('房東 700-5566', '不是我的帳戶（記成支出、收入）');

    await scrollToAndTap(
      tester,
      find.widgetWithText(FilledButton, '匯入 2 筆'),
      page: find.byType(ImportPreviewPage),
    );
    await pumpUntilFound(tester, find.text('匯入 2 筆紀錄？'));
    await pumpUntilSettled(tester);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('會新建'),
      ),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(TextButton, '匯入'));
    await pumpUntil(
      tester,
      () => find.byType(ImportPreviewPage).evaluate().isEmpty,
      description: '結果頁',
    );
    await pumpUntilSettled(tester);

    final rows = await runDb(tester, () => db.select(db.transactions).get());
    final transfer = rows.firstWhere((t) => t.amount == 3000);
    expect(
      (transfer.type, transfer.accountId, transfer.toAccountId),
      (TransactionType.transfer, 2, 1),
    );
    final rent = rows.firstWhere((t) => t.amount == 15000);
    expect(rent.type, TransactionType.expense);
    expect(rent.note, '房租（對方：房東 700-5566）');
    final aliases = await runDb(tester, () => db.accountAliasesDao.all());
    expect(
      {for (final a in aliases) a.alias: a.accountId},
      {'822-****5678': 1, '房東 700-5566': null},
    );
  });
}
