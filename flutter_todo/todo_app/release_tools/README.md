# Bullet Journal｜Windows + Android 更新與發布工具

適用於既有 Flutter 子彈筆記（JournalApp / Journal），原始碼保存在
`C:\Users\user\develop\flutter_todo\todo_app`，GitHub 儲存庫為 `b18c008/BJ`。

## 1. 這套工具做什麼

- 產生 Windows x64 完整安裝 EXE（由 Inno Setup 封裝主程式、DLL、data 與 Visual C++ x64 CRT）。
- 產生可攜 ZIP（完整 Release 目錄 + CRT DLL；解壓後執行原本的主程式 EXE）。
- 產生 Android APK，維持既有 Application ID、簽署金鑰及 shared_preferences 儲存鍵。
- 產生 update.json（版號、build、APK 套件名稱、簽署憑證 SHA-256、發行檔 SHA-256 與大小）。
- 發行使用 GitHub Releases：先建立草稿、確認 4 個附件大小，再將其設為最新正式版本。
- 新版 App 自動在啟動、回前景（至少間隔一分鐘）、前景開啟期間約每 30 分鐘檢查新版。右上角也有「檢查更新」按鈕。
- 使用者按「下載並更新」後，下載、驗證 SHA-256，再開始安裝。
  - Windows 安裝版會關閉 App、顯示自動安裝進度並重新開啟。首次使用請從安裝 EXE 安裝。可攜 ZIP 為手動使用；其任意解壓資料夾不會被更新器覆蓋，更新會轉向正常的安裝目錄。
  - Android 顯示系統安裝確認；若尚未允許此 App 安裝未知來源的應用程式，先進入設定允許，返回按右上角再試（已驗證下載可重用）。Android 手機的政策或管理設定可能阻擋側載。
  - 舊版沒有更新程式，必須先手動安裝第一個含更新功能的版本。
- Web 仍以 Flutter Web / GitHub Pages 發布，本工具不修改 Pages 的 docs，也不提供跨裝置筆記同步。

## 2. 一次性準備

在 VS Code PowerShell（Windows）：

```powershell
& "C:\Users\user\develop\flutter\bin\flutter.bat" doctor -v
winget install --id GitHub.cli -e
winget install --id JRSoftware.InnoSetup -e
```

如果 winget 找不到安裝包，可從 https://cli.github.com/ 與 https://jrsoftware.org/isdl.php 下載。
Inno Setup 需要支援 x64compatible（6.3 或更新）。請注意 Visual Studio 必須有 Desktop development with C++ 工作負載及可再散發 x64 CRT。
重新開啟 VS Code，使 gh.exe 生效。

```powershell
gh auth login --hostname github.com --web
gh auth status
git remote -v
```

請登入有 BJ 寫入權限的帳號。程式不要求或硬編碼 GitHub Token，使用 gh 的認證。
BJ 必須是 Public，否則匿名使用者無法下載更新。公開前檢查 Git 歷史中的個資、帳密、金鑰。更新器驗證 HTTPS 與 SHA-256，但並非獨立數位簽章；Windows 安裝程式未作 Authenticode 簽署，可能出現 SmartScreen 警告。正式發行請使用受信任的程式碼簽署憑證、保護 GitHub 帳號、啟用 2FA，並保管 Android 專用簽署金鑰。勿停用安全防護。

## 3. 安裝工具

將 ZIP 解壓，把整個 `release_tools` 資料夾放在 `todo_app` 下，位置與 lib、android、pubspec.yaml 同層。

```powershell
cd "C:\Users\user\develop\flutter_todo\todo_app"
code .
.\release_tools\setup_updates.bat
```

只需一次。腳本會確認現有 main.dart 的 Journal 類別與原本的 AppBar 標題，備份在
`%LOCALAPPDATA%\BJ_DeveloperBackups`（Git 工作區之外），加入 Windows 平台、
crypto、path_provider，複製更新模組，修改 manifest、Kotlin MainActivity（限原始樣板）、
FileProvider 設定與 Gradle 依賴。保留原本七大筆記功能、ID、簽署設定；如 MainActivity 已有其他客製程式會停止，不覆蓋。

如果你的 AppBar 已改過，請先將更新模板複製到 lib/bj_update/ 並把每個 .dart.template
改名 .dart，依 main.dart 的 Material import 選擇材料套件，手動加入：
```dart
import 'bj_update/update_button.dart';
// AppBar 內（如果已有 actions，要追加到既有列表）
actions: const [BjUpdateButton()],
```
再執行 setup_updates.bat，補齊 Android / Windows 整合。
如果目前路徑不是原來 C 槽路徑，請在 setup_updates.ps1、publish.ps1 修改 $Flutter；
若 GitHub 儲存庫不是 BJ，也要一併調整 Dart 更新網址及發布腳本的 repo/remote 驗證。

## 4. Android 簽署重要事項

第一次發布前，保留曾經交給老師或使用者的舊 APK。
腳本預設使用 Git 根目錄的 `APK\BulletJournal-V1.0.2.apk`（找不到則詢問原 APK 路徑）。
後續版本從最新發布 update.json 取得簽署憑證與套件名；新版 APK 必須相符且 versionCode 更高。
請確認 JAVA_HOME 指向 JDK、Build-Tools 36.0.0 包含 apksigner 與 aapt。
若之前 Flutter 預設使用 debug 簽署，已安裝的使用者只能使用同一把舊金鑰直接覆蓋更新；
通常位於 %USERPROFILE%\.android\debug.keystore。不要將它上傳 GitHub。
Debug 簽署不適合長期正式發行。若尚未對外大量發布，建議先改用專用 release 金鑰，
再以新基準 APK 首次發行（舊 debug 安裝通常必須解除安裝，可能遺失筆記；
先匯出/備份資料；現有 V1.0.2 沒有匯出功能，勿輕易解除安裝）。
本工具不擅自改簽署。若金鑰或 Application ID 不同會停止發布。

## 5. 每次發布

將修改好的 main.dart 儲存，關閉執行中的 Flutter debug / build 程序。

```powershell
cd "C:\Users\user\develop\flutter_todo\todo_app"
.\release_tools\publish.bat
```

或雙擊 publish.bat。初次可輸入 1.1.0，後續可按 Enter 接受預設 patch + 1。
Build 自動比本機 pubspec 與前次 Android APK 都大 1。
在正式開始前輸入 YES；建置、檢查、測試通過後檢查來源暫存摘要，再輸入 YES 才上傳。
腳本只提交指定專案路徑（lib、test、android、windows、pubspec、release_tools 等），不提交
SDK、build 輸出或 APK。它會推送現有 main 分支，因此也請確認沒有不應公開的既有本機提交。
不會強制推送或刪除 Git 歷史。第一次發布前可先執行 git status 與 git diff。

成功後：
- 本機 `build\bj_release\v1.1.0\` 內含 Windows Setup EXE、Windows Portable ZIP、Android APK、update.json 及 Windows 完整目錄。
- GitHub https://github.com/b18c008/BJ/releases/latest
- 永久對應最新版的連結（需成功發布才生效）：
  - https://github.com/b18c008/BJ/releases/latest/download/BulletJournal-Windows-Setup.exe
  - https://github.com/b18c008/BJ/releases/latest/download/BulletJournal-Windows-Portable.zip
  - https://github.com/b18c008/BJ/releases/latest/download/BulletJournal-Android.apk

舊 GitHub 根目錄 APK 資料夾不會被覆蓋；老師應使用 Releases 最新版下載連結。
網站發布仍使用原有 build web --release --base-href "/BJ/" 與 docs 流程。

## 6. 驗收（非常重要）

1. 第一次發布含更新功能的版本，例如 1.1.0；安裝 Windows Setup 與手機 APK。
2. 兩個裝置各新增一筆測試日誌並重新開啟，確認本機保存正常。
3. 發布 1.1.1（可只改一個不影響資料的頁面文字），確認四個附件均存在。
4. 開啟先前 1.1.0（或右上角檢查更新），應偵測新版；在兩平台按下載並更新。
5. Windows 自動重新啟動、Android 手動確認安裝；檢查版本、七大功能、測試日誌是否保留。
6. 測試中斷網路、稍後更新、無安裝權限；不應迫使使用者清除資料。
7. 舊 APK 簽署或版本不符時請停止，勿用解除安裝掩蓋問題。
8. 在沒有 Visual Studio 的另一台 x64 Windows 上測試安裝；ZIP 要完整解壓，不能單獨複製 EXE。

發布前宜以測試機驗證所有步驟。安裝程式/更新功能無法在本次 Linux 工作區實際跑 Windows / Android 編譯與安裝。
資料仍由 shared_preferences 儲存在每台裝置，更新不是雲端資料同步；不要把筆記直接放進安裝目錄。
下載會使用暫存，檔案受 SHA-256 檢查；使用者接受後 Windows App 會關閉進行安裝，請先儲存。舊版本下載暫存可能由系統清理。

## 7. 排錯

- gh.exe/ISCC.exe 找不到：重新開啟 Terminal；確認安裝位置或將 ISCC 加入 PATH。
- Flutter analyze/test 失敗：修正實際輸出，腳本不發布失敗建置。
- Git 有暫存檔或遠端超前：檢查 git status，先提交/取消暫存/正常合併；不要 force push。
- 首次 APK 簽署不同：找回之前簽署用的同一把金鑰，避免原使用者失去資料。
- 發布中斷：到 GitHub Releases 檢查是否留有 draft 或已發布。若 draft 存在，核對附件與 SHA-256，完整後才手動 publish；不完整可刪除草稿後依實際狀態再試。腳本不刪除遠端草稿、tag 或自動回滾版本。暫存區或 pubspec 可能已改動，先檢查工作區後再發行。重試同版需先把 build/bj_release/vX.Y.Z 移到其他安全目錄；已使用的 tag 必須選用新版本。
- Windows 安裝器未有商業程式碼簽章，請先核對官方發行來源及 SHA-256；正式公布前建議加入簽章。
- 雙平台更新需實機測試，工具在新環境下的 SDK/Gradle/Inno 版本可能需調整。
