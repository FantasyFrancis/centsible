# GitHub 發行步驟（目前實際的發行方式）

「上帳了」目前不在 Google Play 上，beta 版這樣發行：

| 東西 | 放在哪裡 | 網址 |
|---|---|---|
| 原始碼 | GitHub 公開專案 | https://github.com/FantasyFrancis/centsible |
| APK 安裝檔、iOS 未簽章 ipa | GitHub Releases | https://github.com/FantasyFrancis/centsible/releases |
| 首頁、隱私權政策、使用手冊、開發報告 | GitHub Pages（發布 `docs/` 資料夾） | https://fantasyfrancis.github.io/centsible/ |
| 意見回饋 | GitHub Issues | https://github.com/FantasyFrancis/centsible/issues |

下面的步驟需要登入你的 GitHub 帳號，請你本人操作。

## 第一次：建立專案並上傳

### 1. 公開前的檢查（已做過，每次推送前可以再跑一次）

```bash
cd ~/test/xiaojizhang
# 金鑰、密碼、資料庫、CSV 不在 git 裡（應該什麼都沒印出來）
git log --all --format= --name-only | sort -u | grep -iE "\.jks|key\.prop|\.sqlite|\.db$|\.csv$"
# key.properties 被忽略
git check-ignore android/key.properties
```

### 2.（建議）讓 commit 顯示成你的 GitHub 帳號

目前的 commit 作者是「小記帳開發者 <dev@localhost>」，不會連到你的 GitHub 個人頁。
想讓作品集看得到是你寫的，可以改用 GitHub 提供的**不公開 email**（不會暴露真實信箱）：

1. GitHub → Settings → Emails → 勾選「Keep my email addresses private」，記下 `數字+FantasyFrancis@users.noreply.github.com`
2. 之後的 commit 用這個身分：
   ```bash
   git config user.name "FantasyFrancis"
   git config user.email "數字+FantasyFrancis@users.noreply.github.com"
   ```

（之前的 commit 維持原樣也沒關係。）

### 3. 在 GitHub 建立空專案

GitHub → 右上角「+」→ New repository：

- Repository name：`centsible`（App 裡的連結用這個名稱，不要改）
- Public
- **不要**勾 Add a README、.gitignore、license（專案裡已經有了）

### 4. 推送（只推乾淨的發行 commit）

本機的 `main` 有完整的開發歷史，但早期的 commit 裡有真實匯出檔的統計數字等個人資料。
所以 GitHub 上只放 `public` 分支：它的內容和 `main` 完全相同，但**只有發行用的 commit，沒有開發過程的歷史**。

```bash
cd ~/test/xiaojizhang
# 用 main 目前的檔案建一個沒有歷史的 commit，放在 public 分支（不會切換分支、不會動到工作目錄）
git branch public "$(git commit-tree 'main^{tree}' -m '上帳了 1.0.2')"
git remote add origin https://github.com/FantasyFrancis/centsible.git
git push -u origin public:main
```

`public:main` 的意思是「把本機的 public 推成 GitHub 上的 main」。**不要推本機的 main**（`git push origin main` 會把整段歷史公開）。

詢問密碼時，要輸入 **Personal access token**，不是 GitHub 的登入密碼：
GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token，
只給 `centsible` 這個專案的「Contents: Read and write」權限。

### 5. 開啟 GitHub Pages

專案 → Settings → Pages：

- Source：Deploy from a branch
- Branch：`main`，資料夾 `/docs` → Save

約 1 分鐘後，https://fantasyfrancis.github.io/centsible/ 和 `.../privacy.html` 就打得開。
（`docs/.nojekyll` 讓 GitHub 直接發布檔案，不經過 Jekyll 轉換。）

### 6. 建立 Release、上傳 APK

專案 → Releases → Draft a new release：

| 欄位 | 填寫 |
|---|---|
| Tag | `v1.1.0`（Create new tag） |
| Title | 上帳了 1.1.0 |
| 說明 | 見下方範本 |
| 附加檔案 | `~/小記帳-安裝檔/centsible-1.1.0.apk`、`centsible-1.1.0-32bit-old-phones.apk` |
| Set as a pre-release | 勾選（beta） |

說明範本：

```markdown
## 上帳了 1.1.0（Beta）

**一般手機下載 `centsible-1.1.0.apk`**。2017 年以前的舊手機若無法安裝，改用 `-32bit-old-phones` 那一個。

安裝方式見[使用手冊](https://fantasyfrancis.github.io/centsible/使用手冊.pdf)第 1 章。
已經裝過舊版的話直接安裝覆蓋，資料會保留，**不要先解除安裝**。

### 這一版
- App 改名為「上帳了」（英文名 Centsible），覆蓋安裝後資料都在，舊的備份檔也能還原
- 「關於」加上隱私權政策、意見回饋連結
- 支援 Android 自動備份（存到你自己的 Google 帳號）

### 檔案的 SHA-256
（貼上 sha256sum 的結果，讓下載的人可以確認檔案沒有被竄改）
```

產生 SHA-256：

```bash
cd ~/小記帳-安裝檔 && sha256sum centsible-1.1.0*.apk
```

> AAB（`上架用/`）不要放上去：那是給 Google Play 的格式，手機不能直接安裝。

### iPhone、iPad 的 ipa（自動）

Release 一發布，GitHub Actions 就會在 Mac 機器上編譯 iOS 版（`.github/workflows/ios.yml`），
約 10～20 分鐘後把 `centsible-1.2.0-unsigned.ipa` **自動附加到同一個 Release**，不用自己上傳。
進度看專案的 Actions 頁面；失敗時 GitHub 會寄信通知。

說明範本加上一段：

```markdown
### iPhone、iPad
`centsible-…-unsigned.ipa` 是沒有簽章的安裝檔，要用 AltStore 以自己的 Apple ID 簽章後安裝，每 7 天要續簽一次。
```

## 之後每一版

1. 改版本號（[簽章與版本號.md](簽章與版本號.md)），建 APK，在本機 `main` 照常 commit
2. 把 main 目前的檔案接在 public 後面，成為一個新的發行 commit，再推上去：
   ```bash
   git branch -f public "$(git commit-tree 'main^{tree}' -p public -m '上帳了 1.1.1')"
   git push origin public:main
   ```
3. 建新的 Release，上傳 APK（`gh release create v1.1.0 --prerelease --title '上帳了 1.1.0' --notes-file 說明.md centsible-1.1.0*.apk`）
4. 不保留舊版時，刪掉舊的 Release 和標籤：`gh release delete v1.0.2 --yes --cleanup-tag`
   （1.1.0 起只留最新版。舊版的程式碼還在 public 的 commit 紀錄裡。）
5. 文件有改的話，Pages 會自動更新

## 授權（你決定）

目前專案**沒有授權條款**：依著作權法，別人可以看程式碼，但不能拿去用或改。
作品集這樣就夠了。如果想開放別人使用，可以加一個 `LICENSE` 檔（常見的是 MIT）。
