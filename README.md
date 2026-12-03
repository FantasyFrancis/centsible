# 上帳了（Centsible）

**看懂錢花到哪裡。** Android 離線記帳 App：收支趨勢、分類比較、淨資產走勢；不用帳號、沒有廣告，App 沒有網路權限，資料只存在你的手機。

<p>
<img src="docs/images/screens/05-趨勢.png" width="200">
<img src="docs/images/screens/04-統計本月.png" width="200">
<img src="docs/images/screens/09-帳戶.png" width="200">
<img src="docs/images/screens/01-明細-dark.png" width="200">
</p>

（畫面中的金額是示範用的編造資料）

- **下載（Beta）**：[GitHub Releases](https://github.com/FantasyFrancis/centsible/releases)・支援 Android 7 以上
- **網站**：https://fantasyfrancis.github.io/centsible/
- **使用手冊**：[Markdown](docs/使用手冊.md)・[PDF](docs/使用手冊.pdf)
- **開發報告**：[Markdown](docs/開發報告.md)・[PDF](docs/開發報告.pdf)
- **意見回饋**：[Issues](https://github.com/FantasyFrancis/centsible/issues)・[隱私權政策](https://fantasyfrancis.github.io/centsible/privacy.html)

## 功能

| | |
|---|---|
| 記帳 | 支出、收入、轉帳；主分類＋子分類；列表與月曆檢視；外幣帳戶 |
| 統計 | 本月圓餅圖與每日支出；收支趨勢、分類比較、單一分類趨勢、淨資產走勢；任意期間報表 |
| 帳戶 | 淨資產／資產／負債、群組、排序、一鍵隱藏金額；帳戶明細顯示每筆之後的餘額，可以和銀行逐筆對帳 |
| 固定收支 | 到期自動記入或先確認金額；從過去的紀錄找出建議 |
| 匯入 | 其他記帳 App 的 CSV（預覽、去重、整批撤銷）；信用卡／銀行截圖透過外部 AI 聊天 App 轉成紀錄；截圖上的帳號自動對應到自己的帳戶 |
| 資料 | 備份與還原（可復原）、匯出 CSV、Android 自動備份 |
| 外觀 | 深色模式、系統字體放大 |

## 技術

- **Flutter**（Dart）・**drift**（SQLite，結構共 6 個版本，含自動化升級測試）・**Riverpod 3**・**fl_chart**
- **411 個自動化測試**：單元、資料庫、升級、畫面，以及 320 寬／字體 2 倍／深色模式的版面壓力測試
- 以 2 萬筆資料做效能分析與調校（記憶化、暫停隱藏分頁的資料監聽）
- Google Play 上架準備：AAB、Play App Signing 方案、隱私權政策、資料安全性表單、商店素材（[docs/上架準備](docs/上架準備/README.md)）

開發方式：以 AI 結對程式設計（Claude Code）完成，我負責需求、每個階段的取捨決策、實機測試與驗收。
每個階段的設計與程式碼解說都寫成講義：[docs/講義](docs/講義/README.md)。

## 專案結構

```
lib/
├── core/       金額、本地日期、幣別、圖示、對外網址、Memo
├── data/       drift 資料表、DAO、觸發器、資料庫升級、備份、匯入、固定收支排程
├── features/   各功能的畫面（records、stats、accounts、categories、recurring、more、home）
├── providers.dart
├── app.dart    主題（淺色、深色）
└── main.dart
test/           結構和 lib/ 對應；test/drift/ 是資料庫升級測試
drift_schemas/  每個資料庫版本的結構快照
tool/           產生 App 圖示、商店圖片、PDF 文件的程式
docs/           講義、使用手冊、開發報告、上架準備、網站（GitHub Pages）
```

## 開發指令

```bash
flutter pub get                    # 安裝相依套件
dart run build_runner build        # 修改資料表或 DAO 後，重新產生 drift 程式碼
dart run drift_dev make-migrations # 改資料表結構、schemaVersion 加 1 之後：存下結構、產生升級步驟與測試樣板
flutter run -d linux               # 在 Linux 桌面執行
flutter test                       # 執行測試
flutter analyze                    # 靜態分析
flutter build apk --release --split-per-abi   # 正式簽章的 APK（需要 android/key.properties）
flutter build appbundle --release             # 上架 Google Play 用的 AAB
python3 -I tool/icon/make_icons.py            # 重新產生 App 圖示
python3 -I tool/store/make_store_graphics.py  # 重新產生商店圖片
python3 -I tool/docs/make_pdf.py              # 使用手冊、開發報告轉 PDF
```

## 文件

- [開發計畫](docs/開發計畫.md)：各階段的計畫、決策與狀態
- [手機安裝測試](docs/手機安裝測試.md)：安裝、完整測試清單、簽章金鑰須知
- [上架準備](docs/上架準備/README.md)：Google Play 上架準備包、GitHub 發行步驟
- [學習講義](docs/講義/README.md)：每個階段的程式碼解說
