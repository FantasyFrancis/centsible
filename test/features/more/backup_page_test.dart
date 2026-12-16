import 'dart:io';

import 'package:centsible/core/app_info.dart';
import 'package:centsible/data/backup/backup_file.dart';
import 'package:centsible/data/backup/backup_service.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/more/more_page.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('zh_TW');
    // 還原的測試會另外開一個資料庫來產生備份檔，是刻意的。
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late AppDatabase db;
  late FakeBackupPlatform platform;
  late MemoryLastBackupStore store;

  setUp(() {
    db = createWidgetTestDb();
    platform = FakeBackupPlatform();
    store = MemoryLastBackupStore();
  });
  tearDown(() async {
    await db.close();
    platform.dispose();
  });

  Future<void> openMore(WidgetTester tester) async {
    await pumpApp(tester, db, platform: platform, lastBackup: store);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilSettled(tester);
  }

  Future<void> openBackupPage(WidgetTester tester) async {
    await openMore(tester);
    await tester.tap(find.text('備份與還原'));
    await pumpUntilFound(tester, find.text('分享備份檔'));
    await pumpUntilSettled(tester);
  }

  /// 用另一個資料庫產生一份備份檔：多一個「信用卡」帳戶和一筆紀錄。
  Future<String> makeBackupFile(WidgetTester tester) {
    return runDb(tester, () async {
      final other = AppDatabase(NativeDatabase.memory());
      final card = await other.accountsDao.createAccount(
        name: '信用卡',
        type: AccountType.credit,
      );
      final food =
          (await other.categoriesDao.watchByType(CategoryType.expense).first)
              .first;
      await other.transactionsDao.addExpense(
        amount: 880,
        accountId: card,
        categoryId: food.id,
        date: DateTime(2026, 11, 3),
      );
      final service = BackupService(
        other,
        workDir: Directory('${platform.workDir.path}/other'),
      );
      final file = await service.createBackup(DateTime(2026, 11, 30));
      await other.close();
      return file.path;
    });
  }

  Future<List<String>> accountNames(WidgetTester tester) =>
      runDb(tester, () async {
        final list = await db.accountsDao.watchBalances().first;
        return [for (final a in list) a.account.name];
      });

  testWidgets('「更多」分頁：沒備份過時用提醒的顏色', (tester) async {
    await openMore(tester);
    final subtitle = tester.widget<Text>(find.text('上次備份：還沒有備份過'));
    final theme = Theme.of(tester.element(find.text('更多').last));
    expect(subtitle.style?.color, theme.colorScheme.error);
    expect(find.text('分類管理'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('版本 $appVersion'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(MorePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('版本 $appVersion'), findsOneWidget);
  });

  testWidgets('最近備份過：顯示幾天前，不用提醒的顏色', (tester) async {
    store.value = DateTime(2026, 11, 29, 20);
    await openMore(tester);
    await pumpUntilFound(tester, find.text('上次備份：3 天前'));
    final subtitle = tester.widget<Text>(find.text('上次備份：3 天前'));
    expect(subtitle.style?.color, isNull);
  });

  testWidgets('分享備份檔：產生備份、記錄備份時間', (tester) async {
    await openBackupPage(tester);
    expect(find.text('上次備份：還沒有備份過'), findsOneWidget);

    await tester.tap(find.text('分享備份檔'));
    await pumpUntilFound(tester, find.text('已送出備份檔'));

    expect(platform.delivered, hasLength(1));
    expect(
      platform.delivered.single.path,
      endsWith('上帳了備份-2026-12-02-1530.db'),
    );
    // 送出的檔案是可以還原的備份。
    final summary = await runDb(
      tester,
      () async => inspectBackup(platform.delivered.single.path),
    );
    expect(summary.accountCount, 2);
    expect(store.value, testNow);
    expect(find.text('上次備份：今天'), findsOneWidget);
  });

  testWidgets('取消分享：不算備份過', (tester) async {
    platform.completes = false;
    await openBackupPage(tester);
    await tester.tap(find.text('存到手機'));
    await pumpUntilSettled(tester);
    await pumpUntil(
      tester,
      () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      description: '處理完畢',
    );
    expect(store.value, isNull);
    expect(find.text('上次備份：還沒有備份過'), findsOneWidget);
  });

  testWidgets('還原：先顯示摘要，確認後取代資料；之後可以復原', (tester) async {
    platform.fileToPick = await makeBackupFile(tester);
    await openBackupPage(tester);
    expect(find.byKey(const Key('undo-card')), findsNothing);

    await tester.tap(find.text('選擇備份檔'));
    await pumpUntilFound(tester, find.text('還原這個備份？'));
    expect(
      find.textContaining('紀錄 1 筆（2026/11/03 – 2026/11/03）\n帳戶 3 個、分類 15 個'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, '還原'));
    await pumpUntilFound(tester, find.text('已還原備份'));
    expect(await accountNames(tester), ['現金', '銀行', '信用卡']);

    await pumpUntilFound(tester, find.byKey(const Key('undo-card')));
    await tester.ensureVisible(find.text('復原到還原前'));
    await tester.tap(find.text('復原到還原前'));
    await pumpUntilFound(tester, find.text('復原到還原前？'));
    await tester.tap(find.widgetWithText(TextButton, '復原'));
    await pumpUntilFound(tester, find.text('已復原到還原前的資料'));
    expect(await accountNames(tester), ['現金', '銀行']);
    await pumpUntilGone(tester, find.byKey(const Key('undo-card')));
  });

  testWidgets('還原時按取消：資料不變', (tester) async {
    platform.fileToPick = await makeBackupFile(tester);
    await openBackupPage(tester);
    await tester.tap(find.text('選擇備份檔'));
    await pumpUntilFound(tester, find.text('還原這個備份？'));
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await pumpUntilGone(tester, find.text('還原這個備份？'));
    expect(await accountNames(tester), ['現金', '銀行']);
  });

  testWidgets('選到不是備份的檔案：說明原因，資料不變', (tester) async {
    final notBackup = File('${platform.workDir.path}/記帳.csv');
    await runDb(tester, () => notBackup.writeAsString('日期,金額\n'));
    platform.fileToPick = notBackup.path;
    await openBackupPage(tester);

    await tester.tap(find.text('選擇備份檔'));
    await pumpUntilFound(tester, find.text('這不是「上帳了」的備份檔。原本的資料沒有變動。'));
    expect(find.text('還原這個備份？'), findsNothing);
    expect(await accountNames(tester), ['現金', '銀行']);
  });

  testWidgets('匯出 CSV：選擇存到手機', (tester) async {
    await openMore(tester);
    await tester.tap(find.text('匯出 CSV'));
    await pumpUntilFound(tester, find.text('存到手機'));
    await pumpUntilSettled(tester);
    await tester.tap(find.text('存到手機'));
    await pumpUntilFound(tester, find.text('CSV 已儲存'));

    expect(platform.delivered.single.path, endsWith('上帳了紀錄-2026-12-02.csv'));
    expect(platform.deliveredMimeTypes.single, 'text/csv');
    // 匯出 CSV 不算備份。
    expect(store.value, isNull);
  });

  testWidgets('從「更多」也能進分類管理', (tester) async {
    await openMore(tester);
    await tester.tap(find.text('分類管理'));
    await pumpUntilFound(tester, find.widgetWithText(Tab, '支出'));
  });
}
