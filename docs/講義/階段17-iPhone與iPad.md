# 階段 17：iPhone 與 iPad 版（1.2.0）

## 這個階段做了什麼

| 項目 | 說明 |
|---|---|
| iOS 專案 | `flutter create --platforms=ios`；bundle id、顯示名稱、繁體中文、圖示 |
| 蘋果規定要附的東西 | 加密宣告、隱私清單 `PrivacyInfo.xcprivacy` |
| 大螢幕版面 | 寬度 600 以上：導覽列移到左側；清單、表單限寬置中；統計「本月」、「報表」左右並排 |
| 雲端編譯 | GitHub Actions 的 Mac 機器編譯**未簽章的 ipa**，自動附加到 Release |
| 安裝方式 | 沒有開發者帳號 → AltStore 用自己的 Apple ID 簽章，每 7 天續簽 |
| 上架準備（不送審） | App Store 表單、隱私問卷、審核備註、iPhone 6.9 吋和 iPad 13 吋截圖 |
| 文件 | 隱私權政策（iCloud 備份）、網站的 iPhone・iPad 說明、測試清單 |

為什麼這樣切？iOS 版最大的困難**不是程式**：Flutter 的程式碼本來就是跨平台的，
這個專案的套件（drift、file_picker、share_plus……）也都支援 iOS。
真正的門檻是**蘋果的生態**：要 Mac 才能編譯、要簽章才能安裝、要年費才能發給別人。
所以這個階段花最多力氣的是「在沒有 Mac、沒有年費的情況下，怎麼讓 App 跑在 iPhone 上」。

### 改了哪些檔案

| 檔案 | 改了什麼 |
|---|---|
| `ios/`（新增） | iOS 專案；`Info.plist`、`PrivacyInfo.xcprivacy`、圖示 |
| `lib/features/common/adaptive.dart`（新增） | 大螢幕的判斷、`ReadableWidth`、`TwoColumns` |
| `lib/features/home/home_shell.dart` | 寬螢幕時用 `NavigationRail` |
| `lib/features/stats/stats_page.dart`、`report_tab.dart` | 用 `TwoColumns` 並排 |
| 其他 18 個畫面 | `body` 包一層 `ReadableWidth` |
| `.github/workflows/ios.yml`（新增） | 雲端編譯 |
| `tool/icon/make_icons.py` | 多產生 iOS 圖示 |
| `test/features/ipad_layout_test.dart`（新增） | iPad 直放、橫放、手機橫放的版面測試 |
| `test/helpers.dart` | `pumpApp` 多一個 `size` 參數 |

---

## 1. 觀念：在 iPhone 上裝 App 的四種方式

Android 可以直接把 APK 傳給別人安裝；iPhone **不行**。每個 App 都必須有蘋果認可的**簽章**，差別只在誰簽、能裝在哪裡：

| 方式 | 誰簽章 | 費用 | 誰能裝 | 期限 |
|---|---|---|---|---|
| App Store | 蘋果（審核後） | US$99／年 | 所有人 | 不過期 |
| TestFlight | 開發者帳號 | US$99／年 | 邀請的人（最多 1 萬） | 每個版本 90 天 |
| Xcode 直接安裝（免費帳號） | 你的免費 Apple ID | 0，但要 Mac | 只有你的裝置 | 7 天 |
| **AltStore／SideStore** | 你的免費 Apple ID | 0 | 只有你的裝置 | 7 天（可自動續簽） |

AltStore 做的事和「Xcode 直接安裝」一樣：用你的 Apple ID 向蘋果申請一張 7 天的開發用憑證，替 ipa 簽章。
差別是它不需要 Mac，而且會在背景自動續簽。

所以流程變成：

```
GitHub Actions（Mac 機器）── 編譯 ──▶ 未簽章 ipa ──▶ GitHub Release
                                                        │
                            你的 iPhone 上的 AltStore ◀─┘ 下載
                              用你的 Apple ID 簽章、安裝
```

> **未簽章的 ipa 放在公開的 Release 安全嗎？** 安全。ipa 裡只有編譯好的 App，沒有任何金鑰；
> 簽章是在每個人自己的裝置上、用自己的 Apple ID 做的。這也代表**其他有 AltStore 的人也能裝**。

---

## 2. 產生 iOS 專案

```bash
flutter create --platforms=ios --org tw.centsible --project-name centsible .
```

- `--platforms=ios`：只補上 `ios/` 資料夾，不動 `lib/` 和其他平台。
- 這一步在 Linux 上也能跑：它只是**產生檔案**，不需要 Xcode。

跑完要檢查 `git status`：

| 變動 | 處理 |
|---|---|
| `ios/`（新增） | 要 |
| `.metadata` 多了 ios 那一段 | 要（記錄這個平台是用哪個 Flutter 版本產生的） |
| `analysis_options.yaml` 排除 `ios/**` | 要（跟 android、linux 一樣） |
| `pubspec.lock` 有兩個套件升了小版本 | **還原**：`git checkout pubspec.lock`，和這個階段無關的變動不要混進來 |

### 2.1 Bundle ID

`--org tw.centsible` 加上專案名稱，產生的是 `tw.centsible.centsible`。改成和 Android 一樣的 `tw.centsible.app`：

```bash
sed -i 's/tw\.centsible\.centsible/tw.centsible.app/g' ios/Runner.xcodeproj/project.pbxproj
```

Bundle ID 一旦用來上架（或在 App Store Connect 建立 App）就**不能改**，改了就是另一個 App。
所以第一次就要定好。

### 2.2 `Info.plist`：App 的身分證

```xml
<key>CFBundleDisplayName</key>
<string>上帳了</string>              <!-- 主畫面圖示底下的名字 -->
<key>CFBundleDevelopmentRegion</key>
<string>zh-Hant</string>              <!-- 開發語言：繁體中文 -->
<key>CFBundleLocalizations</key>
<array><string>zh-Hant</string></array>
<!-- 系統的對話框（例如分享選單、選檔案）會用這個語言 -->

<key>ITSAppUsesNonExemptEncryption</key>
<false/>
<!-- 出口合規：App 沒有用「非豁免」的加密。
     HTTPS、系統內建的加密都算豁免；上帳了根本不連網路。
     不寫的話，每次上傳到 App Store Connect 都要手動回答一次。 -->
```

`Info.plist` 是 XML，用 Python 的 `plistlib` 改比較不會打錯：

```python
import plistlib
d = plistlib.load(open('ios/Runner/Info.plist', 'rb'))
d['CFBundleDisplayName'] = '上帳了'
plistlib.dump(d, open('ios/Runner/Info.plist', 'wb'))
```

### 2.3 隱私清單 `PrivacyInfo.xcprivacy`

2024 年起，App Store 要求每個 App 附一份隱私清單，說明：

1. 有沒有追蹤使用者（`NSPrivacyTracking`）
2. 收集哪些資料（`NSPrivacyCollectedDataTypes`）
3. 用了哪些「**需要申報理由的 API**」，以及理由代碼

第 3 點是重點。有些系統 API 可能被拿來做「裝置指紋」（辨認同一台裝置），蘋果要求說明用途：

| API 類別 | 上帳了哪裡用到 | 理由代碼 | 意思 |
|---|---|---|---|
| UserDefaults | `shared_preferences` 存外觀、上次備份時間 | `CA92.1` | 只讀寫本 App 自己的設定 |
| 檔案時間 | 讀資料庫、備份檔 | `C617.1` | 只讀 App 自己資料夾裡的檔案 |

各套件（file_picker、share_plus……）自己也附有隱私清單，App 的清單只要寫**自己的程式**用到的。

**坑**：只把檔案放進 `ios/Runner/` 是沒用的。Xcode 專案（`project.pbxproj`）不會自動收錄資料夾裡的檔案，
沒有登記的檔案**不會被打包進 App**。要在 `project.pbxproj` 加四個地方：

```
PBXBuildFile        ← 「把這個檔案放進建置」
PBXFileReference    ← 「有這個檔案」
PBXGroup（Runner）   ← 在 Xcode 左邊的檔案樹裡顯示
PBXResourcesBuildPhase ← 「複製到 App 的資源裡」
```

有 Mac 的話，在 Xcode 裡拖進去就會自動加好；沒有 Mac 只能手動加（看 `Main.storyboard` 是怎麼登記的，照著寫）。

### 2.4 圖示

iOS 圖示和 Android 不一樣：

| | Android | iOS |
|---|---|---|
| 形狀 | 自適應：前景 + 背景，系統裁成圓形、方形…… | 給**方形**，系統自己裁圓角 |
| 透明 | 可以（前景圖） | **不可以**，有透明通道 App Store 會退件 |
| 尺寸 | 5 種密度 | 照 `Contents.json` 列的，iPhone + iPad + 1024 商店圖 |

`make_icons.py` 新增的函式：

```python
def ios_icons(visible):
    # visible：和 Android 舊版圖示同一個畫面（自適應圖示看得到的中間部分）
    with open(os.path.join(IOS_ICONS, 'Contents.json'), encoding='utf-8') as f:
        images = json.load(f)['images']   # flutter create 產生的清單
    rgb = visible.convert('RGB')          # 拿掉透明通道
    for image in images:
        points = float(image['size'].split('x')[0])   # '83.5x83.5' → 83.5
        pixels = round(points * int(image['scale'].rstrip('x')))  # '2x' → 167
        rgb.resize((pixels, pixels), Image.LANCZOS).save(
            os.path.join(IOS_ICONS, image['filename']))
```

讀 `Contents.json` 而不是自己寫一份尺寸表：清單只有一個來源，Flutter 以後改了清單也不用跟著改。

---

## 3. 備份在 iOS 上要改嗎？——先查，再決定

直覺會以為「分享、存檔、選檔案」在 iOS 上要另外寫。實際去讀套件的原始碼：

| 功能 | 套件 | iOS 上 |
|---|---|---|
| 分享備份檔 | share_plus 13 | 系統分享選單。iPad 沒給位置時**自動顯示在畫面中央**（舊版會當掉） |
| 存到手機 | file_picker 的 `saveFile` | `UIDocumentPickerViewController` 匯出，原生端先把 bytes 寫成暫存檔 |
| 選檔案 | file_picker 的 `pickFile` | 「檔案」App 的選擇器，選到的檔案複製到暫存資料夾 |
| 資料庫位置 | `getApplicationSupportDirectory` | App 私有的資料夾，「檔案」App 看不到，不會被誤刪 |

結論：**不用改程式**。

```bash
# 怎麼查的：直接看 pub 快取裡套件的原始碼和 README
grep -n "sharePositionOrigin" -A6 ~/.pub-cache/hosted/pub.dev/share_plus-13.3.1/README.md
sed -n 250,300p ~/.pub-cache/hosted/pub.dev/file_picker_darwin-2.5.2/lib/src/file_picker_darwin.dart
```

> 一開始想在 `Info.plist` 加 `UIFileSharingEnabled`（讓「檔案」App 看得到 App 的文件資料夾），
> 後來拿掉了：資料庫不在文件資料夾，打開只會看到一個空資料夾，反而讓人困惑。
> **不需要的設定不要加。**

---

## 4. 大螢幕版面

### 4.1 用多寬來判斷？

Material Design 的「視窗大小分類」：

| 分類 | 寬度 | 例子 | 上帳了的版面 |
|---|---|---|---|
| Compact | < 600 | 手機直放 | 底部導覽列 |
| Medium | 600–839 | 手機橫放、iPad 直放、iPad 分割畫面 | 左側導覽列 |
| Expanded | ≥ 840 | iPad 橫放 | 左側導覽列 |

**判斷的是視窗寬度，不是「是不是 iPad」。** iPad 開分割畫面時，App 可能只有 320 寬，這時就該用手機版面；
手機橫放有 800 多寬，也該用大螢幕版面。所以不用 `Platform.isIOS` 或裝置型號，而是用 `MediaQuery.sizeOf(context).width`。

### 4.2 `adaptive.dart` 逐段解說

```dart
const wideLayoutBreakpoint = 600.0;   // 導覽列換到左邊
const twoColumnBreakpoint = 640.0;    // 內容左右並排（量的是內容區，不是螢幕）
const readableMaxWidth = 720.0;       // 清單、表單最寬多少

bool isWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideLayoutBreakpoint;
```

`MediaQuery.sizeOf` 而不是 `MediaQuery.of(context).size`：
`sizeOf` 只在**尺寸**改變時重建，`of` 會在任何 MediaQuery 欄位改變（例如鍵盤彈出改變 `viewInsets`）時都重建。

```dart
class ReadableWidth extends StatelessWidget {
  ...
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,           // 靠上、水平置中
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
```

為什麼要限寬？清單一列左邊是分類名稱、右邊是金額。在 1300 寬的 iPad 上，兩者之間隔了一千多點，
眼睛要從左邊跑到右邊才知道這筆多少錢。報紙分欄、網頁內文限寬都是同樣的道理。

**約束（constraints）往下傳、尺寸往上報**：

```
Scaffold body 給：寬 1235、高 900（tight，一定要這麼大）
  └ Align：自己佔滿 1235×900，給孩子「最多」1235×900（loose）
      └ ConstrainedBox：再把寬度上限縮到 720 → 給孩子 0~720 × 0~900
          └ ListView：捲動元件會撐到最大 → 720×900
  Align 把 720 寬的孩子放在中間
```

沒有 `Align`，直接 `ConstrainedBox` 的話不會有效果：Scaffold 給的是 tight 約束（寬度「一定是」1235），
`ConstrainedBox` 只能在原本的範圍內再縮，1235 和「最多 720」取交集還是 1235。
`Align`（或 `Center`）的作用就是把 tight 變成 loose。

```dart
class TwoColumns extends StatelessWidget {
  ...
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < twoColumnBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, ?divider, second],   // ?divider：null 時不放
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,   // 兩欄都從上面開始
          children: [Expanded(child: first), Expanded(child: second)],
        );
      },
    );
  }
}
```

- `LayoutBuilder` 量的是「**這個元件拿到多寬**」，不是螢幕多寬。iPad 直放 768 寬，扣掉左側導覽列 81，內容區剩 687，還是夠並排。
  如果用 `MediaQuery` 量螢幕，就沒算到導覽列佔掉的寬度。
- `?divider`：Dart 3.8 的 **null-aware element**，`divider` 是 null 時這個位置什麼都不放。以前要寫 `if (divider != null) divider!`。
- 窄的時候兩塊中間放分隔線，並排的時候不用。

### 4.3 左側導覽列

```dart
Widget build(BuildContext context) {
  final wide = isWideLayout(context);
  final pages = IndexedStack(
    key: _pagesKey,                     // GlobalKey，見下面第 1 點
    ...
  );
  final pending = ref.watch(pendingRecurringProvider);
  return Scaffold(
    body: wide
        ? Row(children: [
            _navigationRail(),
            const VerticalDivider(width: 1),
            Expanded(child: pages),
          ])
        : pages,
    floatingActionButton: _buildFab(),
    bottomNavigationBar: wide && pending.isEmpty
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pending.isNotEmpty) _PendingBanner(count: pending.length),
              if (!wide) _navigationBar(),
            ],
          ),
  );
}
```

重點：

1. **轉向時要用 `GlobalKey` 保住分頁的狀態。** 手機從直放轉成橫放時，`IndexedStack` 從 `body` 直接變成 `Row` 的孩子，
   在元件樹裡的**位置變了**。Flutter 比對新舊兩棵樹時，位置不同就當成不同的元件：把舊的整棵丟掉、重新建一棵。
   結果是：統計頁選到的「報表」跳回「本月」、清單捲回最上面（這些狀態存在各分頁的 `State` 裡，跟著被丟掉）。

   `GlobalKey` 告訴 Flutter「這是同一個元件，只是搬家了」，它會把整棵子樹連同 `State` **搬到新位置**：

   ```dart
   final _pagesKey = GlobalKey();   // 放在 State 裡，每次 build 用同一個
   ```

   `_index`（目前在第幾個分頁）存在 `_HomeShellState`，本來就不受影響；受影響的是**分頁自己的**狀態。
   測試「轉向時分頁的狀態還在」就是驗證這件事：拿掉 `key: _pagesKey` 這一行，測試會失敗。
2. 「固定收支到期」的提示在大螢幕上仍然放在底部。只有它的時候，`bottomNavigationBar` 只放它；什麼都沒有時給 `null`。
3. `SafeArea(right: false)`：iPhone 橫放時左邊是瀏海（或動態島），導覽列要避開；右邊不是導覽列的事。

兩種導覽列的目的地用同一份清單，用 **record** 表示：

```dart
static const _destinations = [
  (icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long, label: '明細'),
  ...
];
```

`(icon: ..., label: ...)` 是 Dart 3 的 record：不用為了三個欄位另外寫一個 class。改名或換圖示只要改一個地方。

### 4.4 套到 18 個畫面

每個畫面的改法都一樣：`body: X` → `body: ReadableWidth(child: X)`。
用一個小腳本做（括號配對找出 `body:` 後面的整段運算式），再交給 `dart format` 排版、`flutter analyze` 檢查。
機械性的改動交給程式，**比手改 18 次可靠**；改完用 `git diff -w`（忽略空白）檢查，每個檔案只多了兩行。

統計頁、首頁沒有套：統計的圖表要用滿寬度，月份才看得多。

---

## 5. 測試大螢幕版面

`pumpApp` 原本固定 400×860，加一個參數：

```dart
Future<void> pumpApp(WidgetTester tester, AppDatabase db, {
  ...
  Size size = const Size(400, 860),
}) async {
  tester.view.physicalSize = size;
```

`ipad_layout_test.dart` 測四種尺寸：

| 測試 | 尺寸 | 驗證 |
|---|---|---|
| iPad 直放 | 768×1024 | 左側導覽列；本月、報表並排；明細清單 ≤ 720 |
| iPad 橫放 | 1366×1024 | 同上；趨勢圖表用滿寬度 |
| 手機橫放、字體 2 倍 | 844×390 | 很矮的螢幕上，導覽列的四個目的地排得下 |
| 手機直放 | 400×860 | 底部導覽列；報表仍然上下排 |
| 轉向 | 400×860 → 860×400 → 400×860 | 統計停在「報表」，轉來轉去都還在 |

「並排」怎麼驗證？比較兩個元件的位置：

```dart
void expectSideBySide(WidgetTester tester, Finder left, Finder right) {
  final a = tester.getRect(left);
  final b = tester.getRect(right);
  expect(a.right, lessThanOrEqualTo(b.left));   // 左邊的在右邊的左側
  expect(b.top, lessThan(a.bottom));            // 而且不是上下排
}
```

### 坑 1：比錯對象

第一版用 `find.widgetWithText(ListTile, '飲食')` 當右欄。測試失敗：右欄的頂端比圓餅圖的底部還低。
版面其實是對的，是測試錯了。排行依金額排序，測試資料裡飲食金額最小，排在第 5 列，當然在圓餅圖下面。
改成 `find.byType(CategoryLegendTile).first`，也就是排行的第一列。

**測試失敗時，先確認是程式錯還是測試錯。**

### 坑 2：量到外框

驗證「明細清單 ≤ 720 寬」，第一版量 `ReadableWidth` 本身，結果 1285：
`ReadableWidth` 最外層是 `Align`，它佔滿整個 body。要量的是裡面的 `ConstrainedBox`。

### 用眼睛看

測試只能驗證「沒有超出畫面」、「位置關係對」。好不好看，要畫出來看。
方法同階段 13.1：`matchesGoldenFile` 把畫面存成 PNG（暫時的測試，看完就刪）。

**坑 3**：測試環境沒有中文字型，字會變成方塊。用 `FontLoader` 把 Noto Sans CJK 載入成 `Roboto`（Material 在測試裡預設的字型名稱）。
用 Droid Sans Fallback 的話中文正常但**數字變方塊**，因為那個字型沒有拉丁字母和數字。

---

## 6. 雲端編譯：GitHub Actions

`.github/workflows/ios.yml` 的重點：

```yaml
on:
  release:
    types: [published]   # 發布 Release（含 pre-release）時
  workflow_dispatch:     # Actions 頁面的「Run workflow」按鈕

permissions:
  contents: write        # 要把檔案附加到 Release

jobs:
  build:
    runs-on: macos-latest          # 公開的 repo 免費
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          flutter-version: 3.50.1  # 和開發時同一版
      - run: flutter pub get
      - run: flutter build ios --release --no-codesign
      - name: 打包成 ipa
        run: |
          mkdir Payload
          cp -R build/ios/iphoneos/Runner.app Payload/
          zip -qry "$IPA" Payload
      - run: gh release upload "${{ github.event.release.tag_name }}" "$IPA" --clobber
```

- **ipa 就是 zip**，裡面一個 `Payload/` 資料夾，資料夾裡是 `Runner.app`。`--no-codesign` 編出來的 `.app` 直接包起來就是未簽章的 ipa。
- `zip -y`：保留符號連結（.app 裡的 framework 會用到），不加會變成複製兩份，甚至壞掉。
- 為什麼用 `release: published` 而不是推 tag 觸發？目前的發行流程是 `gh release create` 一次建立 tag 和 Release。
  用 Release 觸發的話，Release 一定已經存在，上傳不會失敗。
- `--clobber`：同名檔案已經存在就覆蓋，重跑 workflow 不會出錯。
- `drift` 產生的 `*.g.dart` 有放進 git，所以雲端不用跑 `build_runner`。

**這個 workflow 在本機沒辦法測。** 第一次真正執行要等推到 GitHub、發布 Release 之後，所以把結果列進測試清單。

---

## 7. App Store 準備（備而不用）

見 [上架準備/AppStore.md](../上架準備/AppStore.md)。幾個和 Google Play 不同的地方：

| | Google Play | App Store |
|---|---|---|
| 開發者帳號 | 一次 US$25 | 每年 US$99 |
| 隱私問卷 | 資料安全性表單 | 「App 隱私」營養標示 + 隱私清單檔 |
| 測試 | 封閉測試 12 人 14 天 | TestFlight，沒有人數下限 |
| 截圖 | 手機一組 | 有支援 iPad 的話，**iPhone 和 iPad 各一組** |
| 個人開發者 | 顯示開發者名稱 | 顯示**真實姓名** |

隱私問卷的答案三個地方要一致：隱私權政策網頁、App Store 的 App 隱私、`PrivacyInfo.xcprivacy`。
這次隱私權政策多寫了一段 **iCloud 備份**：iOS 預設會把 App 的資料一起備份到使用者的 iCloud，
和 Android 自動備份一樣，是系統功能、開發者拿不到，但要誠實告訴使用者。

---

## 開發時踩到的坑（整理）

| 坑 | 原因 | 解法 |
|---|---|---|
| `flutter create` 順手升級了 `pubspec.lock` | 它會跑 `pub get` | `git checkout pubspec.lock` |
| `sed` 改 `developmentRegion` 沒作用 | `project.pbxproj` 用 tab 縮排，層數猜錯 | 用 `^\(\t*\)` 抓任意層數的 tab |
| 隱私清單沒被打包 | Xcode 專案沒登記這個檔案 | 在 `project.pbxproj` 加四個地方 |
| 並排測試失敗 | 拿排在第 5 列的分類比較 | 比較排行的第一列 |
| 限寬測試量到 1285 | 量到外層的 `Align` | 量裡面的 `ConstrainedBox` |
| 截圖的數字變方塊 | 借用的字型沒有數字 | 改用 Noto Sans CJK |
| 轉向後統計跳回「本月」 | 分頁在元件樹裡的位置變了，Flutter 重建整棵 | `IndexedStack` 加 `GlobalKey` |

---

## 練習題

1. **改分界**：把 `twoColumnBreakpoint` 改成 900，跑 `ipad_layout_test.dart`。哪個尺寸的測試會失敗？為什麼？（提示：iPad 直放的內容區有多寬？）
2. **趨勢也並排**：在 iPad 橫放時，讓「收支趨勢」和「淨資產走勢」兩張圖左右並排。要注意什麼？（提示：圖表寬度變一半，月份放不下時會變成可以左右捲動。）
3. **明細的雙欄**：大螢幕上，左邊是明細清單、右邊是點選那筆紀錄的詳細內容（iPad 的郵件 App 就是這樣）。想想看：右邊要放什麼？點了之後還要不要開新頁面？
4. **找出 Android 平板也適用**：這個階段的版面改動，在 Android 平板、折疊手機打開時一樣有效嗎？為什麼不用另外寫？
5. **讀 workflow 的執行紀錄**：發布 1.2.0 之後，到 GitHub 的 Actions 頁面點開那次執行，找出 `flutter build ios` 花了多久、ipa 多大。
