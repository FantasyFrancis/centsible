# 上架準備（Google Play、App Store）

> 狀態：**準備完成，尚未送出**。實際發行用 APK（GitHub Releases），見 [GitHub 發行步驟](GitHub發行步驟.md)。
> 這個資料夾把上架 Google Play 需要的東西全部準備好，日後要上架時照著做就可以。
> iPhone、iPad 版的 App Store 準備見 [AppStore.md](AppStore.md)（階段 17）。

## 這個資料夾有什麼

| 檔案 | 內容 |
|---|---|
| [商店頁面.md](商店頁面.md) | App 名稱、簡短說明、完整說明、分類、要上傳哪幾張截圖 |
| [PlayConsole表單.md](PlayConsole表單.md) | 資料安全性、內容分級、目標年齡層、金融功能、廣告等問卷，每一題的答案和理由 |
| [簽章與版本號.md](簽章與版本號.md) | Play App Signing 要怎麼選、為什麼；versionCode 的規則 |
| [上架流程.md](上架流程.md) | 從申請開發者帳號到正式上架的每一步，包括 12 人 14 天的封閉測試 |
| [AppStore.md](AppStore.md) | App Store 版：要填的內容、隱私問卷、審核備註、截圖、有開發者帳號後的步驟 |
| [GitHub發行步驟.md](GitHub發行步驟.md) | 目前實際的發行方式：GitHub 專案、Releases、Pages |
| `商店圖片/` | 512 圖示、1024×500 宣傳圖（`tool/store/make_store_graphics.py` 產生） |
| `商店圖片/appstore/` | App Store 截圖：iPhone 6.9 吋、iPad 13 吋各 5 張（編造的資料） |
| `../images/screens/` | 1080×1920 手機截圖，淺色、深色各 15 張（編造的資料） |
| `../privacy.html` | 隱私權政策（GitHub Pages 發布後的網址見下方） |

## 準備好的東西

| 項目 | 狀態 | 位置 |
|---|---|---|
| AAB（上架用的安裝包格式） | ✅ 1.1.0（versionCode 2102），已用正式金鑰簽章並驗證 | `~/小記帳-安裝檔/上架用/centsible-1.1.0.aab`（66 MB，不進 git）。重建：`flutter build appbundle --release` |
| targetSdk | ✅ 36（Android 16），符合 Play 的最新要求 | `flutter.targetSdkVersion` |
| 權限 | ✅ 沒有網路權限、沒有任何危險權限 | `aapt2 dump badging` 檢查過 |
| 隱私權政策網址 | ✅ 內容完成，push 到 GitHub 並開啟 Pages 後生效 | https://fantasyfrancis.github.io/centsible/privacy.html |
| App 內的隱私權政策連結 | ✅ 更多 → 關於 → 隱私權政策 | `lib/core/app_links.dart` |
| 商店圖示、宣傳圖、截圖 | ✅ | `商店圖片/`、`../images/screens/` |
| 商店文字 | ✅ | [商店頁面.md](商店頁面.md) |
| 問卷答案 | ✅ | [PlayConsole表單.md](PlayConsole表單.md) |
| 聯絡方式 | ✅ GitHub Issues（Play 另外要求一個 email，見下方待辦） | |
| 版本號規則 | ✅ APK 和 AAB 的 versionCode 相同，只增不減 | [簽章與版本號.md](簽章與版本號.md) |

## 真的要上架時才需要做的（需要你本人）

- [ ] 申請 Google Play 開發者帳號（一次 25 美元、身分驗證）
- [ ] 準備一個公開的聯絡 email（Play 規定一定要有，會顯示在商店頁面）
- [ ] 在 Play Console 搜尋「上帳了」有沒有同名 App，必要時調整名稱
- [ ] Play App Signing：**上傳現有金鑰**（[簽章與版本號.md](簽章與版本號.md) 第 1 節）
- [ ] 照 [上架流程.md](上架流程.md) 建立 App、填表單、上傳 AAB

## 送審前檢查清單

- [ ] `pubspec.yaml` 的版本號比上一版大（versionCode 也要比所有已發行的 APK 大）
- [ ] `flutter analyze` 沒有問題、`flutter test` 全部通過
- [ ] `flutter build appbundle --release`，用 `keytool -printcert -jarfile` 確認簽章 SHA-256 是 `DF:03:DE:72:…:73:1E`
- [ ] 隱私權政策網址打得開，內容和 App 的實際行為一致
- [ ] 資料安全性表單：「不收集、不分享」，和隱私權政策一致
- [ ] 商店截圖是目前版本的畫面，沒有真實的個人資料
- [ ] 商店文字沒有使用其他 App 的商標名稱
- [ ] 版本資訊（更新內容）寫好，例如「新增深色模式」
- [ ] 至少在一支實體手機上照 [手機安裝測試.md](../手機安裝測試.md) 測過
