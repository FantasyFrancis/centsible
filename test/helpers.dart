import 'package:centsible/app.dart';

import 'dart:io';

import 'package:centsible/core/app_links.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/accounts/account_view_settings.dart';
import 'package:centsible/features/more/appearance_settings.dart';
import 'package:centsible/features/more/backup_providers.dart';
import 'package:centsible/features/more/screenshot_import_page.dart';
import 'package:centsible/features/records/category_grid.dart';
import 'package:centsible/providers.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 測試裡固定的「今天」：2026 年 12 月 2 日（星期三）。
final testToday = DateTime(2026, 12, 2);

/// widget 測試用的記憶體資料庫。
///
/// closeStreamsSynchronously：畫面卸載時立刻關閉監看中的查詢。
/// drift 預設會用計時器延後關閉，但 widget 測試裡的時間是假的，
/// 那個計時器永遠不會觸發，測試就會卡住。
AppDatabase createWidgetTestDb() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

/// 記憶體裡的剪貼簿（截圖匯入的「複製指令」「貼上」用）。
class MemoryClipboard implements ClipboardPort {
  String? text;

  @override
  Future<void> copy(String text) async => this.text = text;

  @override
  Future<String?> paste() async => text;
}

/// 假的「用瀏覽器打開」：只記錄打開了哪些網址。
class FakeUrlOpener implements UrlOpener {
  final opened = <String>[];

  /// false：模擬手機上沒有瀏覽器。
  bool succeeds = true;

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return succeeds;
  }
}

/// 測試裡固定的「現在」：testToday 的下午 3 點半。
final testNow = DateTime(2026, 12, 2, 15, 30);

/// 用手機大小（預設 400×860，iPad 測試會傳 [size]）顯示整個 App，資料庫換成 [db]、今天固定為 [testToday]。
///
/// 分享、存檔、選檔案換成 [platform]（預設是什麼都不做的假實作），
/// 上次備份時間存在記憶體裡的 [lastBackup]。
Future<void> pumpApp(
  WidgetTester tester,
  AppDatabase db, {
  FakeBackupPlatform? platform,
  MemoryLastBackupStore? lastBackup,
  MemoryAccountViewStore? accountView,
  MemoryClipboard? clipboard,
  MemoryAppearanceStore? appearance,
  ThemeMode themeMode = ThemeMode.light,
  AppLinks? links,
  FakeUrlOpener? urlOpener,
  DateTime? today,
  Size size = const Size(400, 860),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final fakePlatform = platform ?? FakeBackupPlatform();
  addTearDown(fakePlatform.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(today ?? testToday),
        nowProvider.overrideWithValue(() => testNow),
        backupPlatformProvider.overrideWithValue(fakePlatform),
        lastBackupStoreProvider.overrideWithValue(
          lastBackup ?? MemoryLastBackupStore(),
        ),
        accountViewStoreProvider.overrideWithValue(
          accountView ?? MemoryAccountViewStore(),
        ),
        clipboardProvider.overrideWithValue(clipboard ?? MemoryClipboard()),
        appearanceStoreProvider.overrideWithValue(
          appearance ?? MemoryAppearanceStore(themeMode),
        ),
        initialThemeModeProvider.overrideWithValue(themeMode),
        appLinksProvider.overrideWithValue(links),
        urlOpenerProvider.overrideWithValue(urlOpener ?? FakeUrlOpener()),
      ],
      child: const XiaoJiZhangApp(),
    ),
  );

  // 測試結束時（不論成功或失敗）先卸載畫面，讓 drift 的監看查詢結束，
  // 之後關閉資料庫才不會卡住。如果寫在測試的最後一行，
  // 測試一失敗就不會執行到，接下來的測試全部會卡住。
  addTearDown(() => tester.pumpWidget(const SizedBox()));
}

/// 重複「在真實時間裡等一下，再重畫一次」，直到 [done] 成立。
///
/// 為什麼不用 pumpAndSettle？
/// - widget 測試裡的時間是假的，但資料庫查詢需要真正的非同步時間才會完成，
///   所以要用 runAsync 暫時回到真實時間，讓查詢有機會跑完。
/// - 載入中的轉圈動畫永遠不會停，pumpAndSettle 會一直等到逾時。
///
/// 重畫時讓假時間前進 50 毫秒，換頁、對話框這些動畫才會往下播；
/// 用 pump() 不帶時間的話，假時間不會前進，動畫會一直停在第一格。
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  required String description,
}) async {
  for (var i = 0; i < 50; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (done()) return;
  }
  throw TestFailure('重畫 50 次仍未達成：$description');
}

/// 等到畫面上出現 [finder]。
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) => pumpUntil(
  tester,
  () => finder.evaluate().isNotEmpty,
  description: '找到 $finder',
);

/// 等到 [finder] 從畫面上消失，例如關閉的頁面播完離場動畫。
Future<void> pumpUntilGone(WidgetTester tester, Finder finder) => pumpUntil(
  tester,
  () => finder.evaluate().isEmpty,
  description: '不再有 $finder',
);

/// 等到沒有任何動畫在播放。
///
/// 「找到某個 Widget」不代表動畫播完了：新頁面一放進畫面樹就找得到，
/// 但它可能還在從螢幕右邊滑進來，這時候去點它的按鈕會點不到。
/// 所以換頁之後、操作之前，先呼叫這個函式。
Future<void> pumpUntilSettled(WidgetTester tester) => pumpUntil(
  tester,
  () => !tester.binding.hasScheduledFrame,
  description: '動畫播放完畢',
);

/// 在真實時間裡執行資料庫操作（例如事先建立測試資料）。
Future<T> runDb<T>(WidgetTester tester, Future<T> Function() action) async {
  return (await tester.runAsync(action)) as T;
}

/// 假的系統功能：不開系統畫面，只記錄 App 要求了什麼。
class FakeBackupPlatform implements BackupPlatform {
  /// App 的資料夾：第一次用到時才建立暫存資料夾。
  Directory get workDir =>
      _workDir ??= Directory.systemTemp.createTempSync('xjz-test-');
  Directory? _workDir;

  /// 使用者在分享選單或存檔畫面是否完成（false 代表取消）。
  bool completes = true;

  /// 下一次「選擇檔案」要回傳的路徑；null 代表使用者取消。
  String? fileToPick;

  /// 分享或儲存過的檔案（複製一份保存，App 之後刪掉原檔也不影響）。
  final delivered = <File>[];
  final deliveredMimeTypes = <String>[];

  @override
  Future<Directory> workDirectory() async => workDir;

  @override
  Future<bool> share(File file, {required String mimeType}) =>
      _deliver(file, mimeType);

  @override
  Future<bool> saveAs(File file, {required String mimeType}) =>
      _deliver(file, mimeType);

  Future<bool> _deliver(File file, String mimeType) async {
    if (!completes) return false;
    final kept = Directory('${workDir.path}/delivered')
      ..createSync(recursive: true);
    final name = file.uri.pathSegments.last;
    delivered.add(await file.copy('${kept.path}/${delivered.length}-$name'));
    deliveredMimeTypes.add(mimeType);
    return true;
  }

  @override
  Future<String?> pickFile() async => fileToPick;

  void dispose() {
    final dir = _workDir;
    if (dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// 存在記憶體裡的「上次備份時間」。
class MemoryLastBackupStore implements LastBackupStore {
  MemoryLastBackupStore([this.value]);

  DateTime? value;

  @override
  Future<DateTime?> read() async => value;

  @override
  Future<void> write(DateTime time) async => value = time;
}

/// 捲動 [page] 裡的清單，直到看得到 [target]，再點它。
///
/// 表單是 ListView，只會建立畫面上看得到的部分。表單變長之後，
/// 下方的按鈕（例如「儲存」）一開始根本還沒被建立，ensureVisible 找不到它，
/// 所以要用捲動的方式去找。
Future<void> scrollToAndTap(
  WidgetTester tester,
  Finder target, {
  required Finder page,
}) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find
        .descendant(of: page, matching: find.byType(Scrollable))
        .first,
  );
  await pumpUntilSettled(tester);
  await tester.tap(target);
}


/// 新增紀錄表單裡的分類按鈕（階段 19 改成圖示格子，不再是 ChoiceChip）。
Finder categoryButton(String name) => find.descendant(
  of: find.byType(CategoryGrid),
  matching: find.text(name),
);

/// 表單裡這個分類是不是選取中。
bool isCategorySelected(WidgetTester tester, String name) {
  final semantics = tester.widget<Semantics>(
    find
        .ancestor(
          of: categoryButton(name),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.selected != null,
          ),
        )
        .first,
  );
  return semantics.properties.selected!;
}

/// 先捲到看得到再點。新增紀錄表單下面有計算機鍵盤，比較下面的欄位常常在畫面外。
///
/// 剛打完金額時，輸入框會自己捲回游標的位置（有動畫），要等它停了再捲，否則會點歪。
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await pumpUntilSettled(tester);
  await tester.ensureVisible(finder);
  await pumpUntilSettled(tester);
  await tester.tap(finder);
}
