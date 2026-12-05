# App Store 上架準備（iPhone、iPad）

> 狀態：**準備完成，尚未申請開發者帳號**。目前 iOS 版用 GitHub Releases 的**未簽章 ipa + AltStore** 安裝（見 [手機安裝測試.md](../手機安裝測試.md) 第五節）。
> 這份文件把 App Store Connect 要填的東西都先寫好，日後有帳號時照著做。

## 一、現況

| 項目 | 狀態 | 位置 |
|---|---|---|
| iOS 專案 | ✅ iPhone + iPad，iOS 15 以上 | `ios/` |
| Bundle ID | ✅ `tw.centsible.app`（和 Android 的 applicationId 相同） | `ios/Runner.xcodeproj/project.pbxproj` |
| 顯示名稱 | ✅ 上帳了；開發語言繁體中文 | `ios/Runner/Info.plist` |
| 版本號 | ✅ 和 Android 共用 `pubspec.yaml`：1.2.0（版本）、2103（build） | |
| 圖示 | ✅ 全部尺寸，不透明（App Store 規定） | `tool/icon/make_icons.py` 產生 |
| 出口合規（加密） | ✅ `ITSAppUsesNonExemptEncryption = NO`，上傳時不用再回答 | `Info.plist` |
| 隱私清單 | ✅ 不追蹤、不收集；申報 UserDefaults（CA92.1）和檔案時間（C617.1） | `ios/Runner/PrivacyInfo.xcprivacy` |
| 雲端編譯 | ✅ 發行 Release 時自動編譯未簽章 ipa | `.github/workflows/ios.yml` |
| 商店截圖 | ✅ iPhone 6.9 吋 5 張、iPad 13 吋（橫放）5 張 | `商店圖片/appstore/` |
| 隱私權政策 | ✅ 已加上 iPhone、iPad 和 iCloud 備份的說明 | `../privacy.html` |
| 簽章、TestFlight | ⏸ 要 Apple Developer Program（US$99／年） | 見第四節 |

## 二、App Store Connect 要填的內容

### App 資訊

| 欄位 | 填寫 |
|---|---|
| 名稱（上限 30 字） | `上帳了：收支圖表記帳本`（和 Play 相同；同名被用走時改副標） |
| 副標題（上限 30 字） | `看懂錢花到哪裡，資料只存手機` |
| 主要語言 | 繁體中文 |
| Bundle ID | `tw.centsible.app` |
| SKU | `centsible`（自己看的代號，不公開） |
| 類別 | 主要：財經（Finance）；次要：工具程式（Utilities） |
| 內容版權 | 不含第三方內容 |
| 年齡分級 | 問卷全部選「無」→ **4+** |
| 價格 | 免費 |

### 版本資訊

**宣傳文字**（上限 170 字，不用送審就能改）：

```
離線記帳：收支趨勢、分類比較、淨資產走勢一目了然。iPad 上圖表和報表左右並排，看得更清楚。不用帳號、沒有廣告。
```

**描述**：用 [商店頁面.md](商店頁面.md) 的「完整說明」，再做兩個改動：

1. 「資料只存在你的手機」改成「資料只存在你的 iPhone 或 iPad」
2. 「Android 自動備份」那一句改成「iCloud 備份（如果你有開啟）會一起備份 App 的資料」

**關鍵字**（上限 100 字元，用半形逗號分隔、不加空格；名稱裡已有的字不用重複）：

```
記帳,理財,預算,收支,帳本,花費,支出,存錢,淨資產,信用卡,報表,圓餅圖,離線,隱私
```

**支援網址**：`https://github.com/FantasyFrancis/centsible/issues`
**行銷網址**：`https://fantasyfrancis.github.io/centsible/`
**隱私權政策網址**：`https://fantasyfrancis.github.io/centsible/privacy.html`

### App 隱私（「營養標示」）

「你或你的第三方合作夥伴是否從此 App 收集資料？」→ **否，我們不從此 App 收集資料**

理由（和 Play 的資料安全性表單一致）：
- 資料只存在裝置上，沒有伺服器
- 分享備份檔、截圖匯入是使用者自己把資料交給別的 App，依 Apple 的定義不算「收集」
- iCloud 備份由 Apple 執行，開發者拿不到

### 審核備註（App Review Information）

```
上帳了 is an offline bookkeeping app. No account or login is needed, so no demo account is required.
All data is stored on the device; the app has no server and no networking code.
To try it: tap + on the 明細 (Records) tab to add an expense, then open 統計 (Stats).
"截圖匯入" (screenshot import) only copies a text prompt to the clipboard; the user pastes it into an AI chat app
of their choice, then pastes the CSV reply back. The app itself never sends images or text anywhere.
```

聯絡資訊要填姓名、電話、email（只給審核人員看，不公開）。

### 截圖

| 裝置 | 規定尺寸 | 檔案 |
|---|---|---|
| iPhone 6.9 吋 | 1290 × 2796（直） | `商店圖片/appstore/iphone-01…05` |
| iPad 13 吋 | 2732 × 2048（橫） | `商店圖片/appstore/ipad-01…05` |

順序：明細 → 統計本月 → 趨勢 → 報表 → 帳戶。資料是編造的，產生方法同 [階段 15 講義 8.1 節](../講義/階段15-發行準備.md)。
App Store 會用 6.9 吋的截圖自動縮給其他尺寸的 iPhone，13 吋的縮給其他 iPad，所以各一組就夠。

## 三、送審時可能被問的問題

| 審核準則 | 可能的疑慮 | 回答 |
|---|---|---|
| 4.2 最低功能 | 「只是網頁包成 App？」 | 不是，原生編譯的 Flutter App，完全離線、有圖表、帳戶、固定收支、備份還原 |
| 5.1.1 資料收集 | 截圖匯入會不會傳資料 | 只複製文字到剪貼簿，由使用者自己貼到別的 App；App 內有隱私提醒 |
| 2.3.10 其他平台 | 截圖或描述提到 Android | 描述照上面改過；截圖是 iOS 尺寸。**注意**：畫面是 Material 風格，這是允許的 |
| 5.2 商標 | 匯入「其他記帳 App」的 CSV | 描述和畫面都不寫其他 App 的名稱 |

## 四、有開發者帳號之後（需要你本人）

1. **申請**：developer.apple.com/programs → 以個人身分加入（US$99／年；Apple ID 要開兩步驟驗證）。
   ⚠️ 個人身分的話，App Store 和 TestFlight 上的「開發者」會顯示**你的真實姓名**。
2. **註冊 Bundle ID**：Certificates, Identifiers & Profiles → Identifiers → `+` → App IDs → `tw.centsible.app`，不用勾任何 Capability。
3. **建立 App**：App Store Connect → 我的 App → `+` → 新增 App，填第二節的內容。
4. **API 金鑰**（讓 GitHub Actions 能簽章、上傳）：App Store Connect → 使用者與存取權限 → 整合 → App Store Connect API → 產生金鑰（權限選 App 管理），下載 `.p8`（**只能下載一次**）。
   把 Issuer ID、Key ID、`.p8` 內容放到 GitHub 專案的 Settings → Secrets and variables → Actions。
   **不要**把 `.p8` 放進 git。
5. **改 workflow**：把 `ios.yml` 的「編譯（不簽章）」改成用金鑰自動簽章並上傳到 TestFlight（到時候再一起做）。
6. **TestFlight**：
   - 內部測試（自己、最多 100 個 App Store Connect 成員）：不用審核，上傳後就能裝
   - 外部測試（公開連結，最多 10,000 人）：第一個版本要過 Beta 審核，通常一天內
   - 每個版本 **90 天後過期**，要持續上傳新版
7. **正式上架**：在 App Store Connect 選一個 TestFlight 測過的版本 → 送審。

## 五、送審前檢查清單

- [ ] `pubspec.yaml` 的 build 號碼（`+` 後面）比所有上傳過的版本大
- [ ] `flutter analyze` 沒有問題、`flutter test` 全部通過
- [ ] 在 iPhone **和** iPad 上照 [手機安裝測試.md](../手機安裝測試.md) 測過，iPad 直放、橫放、分割畫面都看過
- [ ] 隱私權政策網址打得開，內容和 App Store 的「App 隱私」一致
- [ ] 截圖是目前版本的畫面，沒有真實的個人資料
- [ ] 描述沒有提到 Android、Google Play 或其他 App 的名稱
