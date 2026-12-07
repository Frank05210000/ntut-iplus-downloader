<p align="center">
  <img src="assets/AppIcon-1024.png" width="128" height="128" alt="NTUT i-Plus Downloader Icon" />
</p>

<h1 align="center">NTUT i-Plus Downloader（北科 i-Plus 教材與影片下載器）</h1>

<p align="center">
  專為國立臺北科技大學學生打造的 <strong>原生 macOS SwiftUI 桌面工具</strong>。<br/>
  基於 <a href="https://github.com/NEO-TAT/tat_flutter">NEO-TAT/tat_flutter</a> 的單一登入（SSO）與 Cookie 維持架構，支援透過「學期 → 課表與側邊導航列」自由勾選下載 i-Plus 教材文件與上課錄影。
</p>

---

## 核心特色

- **原生 macOS 體驗（SwiftUI）**
  - 採用 `NavigationSplitView` 打造符合 macOS 人機介面規範的桌面工具，完整支援深／淺色模式與鍵盤快捷鍵（`⌘R` 重整、`⌘A` 全選、`⌘,` 設定）。
  - 零瀏覽器依賴、零背景伺服器，直接編譯成獨立雙擊即用的 `.app`。

- **持久維持登入狀態（Keychain + CookieJar + 自動續登）**
  - 帳密透過 **macOS Keychain** 安全儲存，所有系統（`app.ntut.edu.tw`、`aps.ntut.edu.tw`、`istudy.ntut.edu.tw`、`istream.ntut.edu.tw`）的 Cookie 持久化保存於本機。
  - 自動過濾北科伺服器回傳的異常 `BIGipServer` Cookie，並自動將校方遺留的 `http://*.ntut.edu.tw` 跳轉升級為 HTTPS。
  - 每次操作前透過 `sessionCheckApp.do` 檢查北科單一 Session 是否存活，若遭其他裝置踢除或過期，背景自動無感重登並重新換發子系統 SSO。

- **學期 → 週課表網格 ＋ 左側課程導航列**
  - 支援切換歷年學期，自動過濾撤選課程。
  - 提供「週一～週五（週末有課自動展開）網格課表」與「左側課程名稱導航列」雙入口，點擊任一課程即可進入教材勾選頁。

- **突破限制：自由勾選下載教材與 `istream` 上課錄影**
  - 完整解析 i-Plus SCORM 教材目錄（PDF、簡報、文件、壓縮檔與 `[錄]` 上課錄影），支援關鍵字搜尋、類型篩選（全部／教材檔案／上課錄影）與多選勾選。
  - 支援直接下載原本不給批次下載的 `istream.ntut.edu.tw` 課程影片，預設採用 `https://istream.ntut.edu.tw/videoplayer/lectureStream.php?channel=2`（投影片／主畫面），並可在工具列或設定頁切換其他軌道（如 `channel=1` 教室鏡頭）。

- **高效能分流下載引擎與防抖動介面**
  - 採用 `URLSessionDataDelegate` 區塊串流寫入（`.part` 暫存檔完成後原子更名），搭配 200ms 進度節流與背景非同步磁碟掃描，高速下載大檔影片時介面依然流暢不抖動。
  - **一般檔案**最多 3 筆並行下載；**上課錄影**採嚴格序列化佇列（開啟影片頁綁定 PHP Session → 串流下載完成 → 再換下一支），確保多支影片批次下載時絕不互相覆蓋。
  - 自動依 `<下載資料夾>/<學期>/<課程名稱>/<檔名>` 整理歸檔，已存在且非空的同名檔案自動跳過。

---

## 系統需求

- macOS 13.0 (Ventura) 或更新版本
- Swift 5.9+ / Command Line Tools（編譯用）

---

## 建置與執行

```bash
# 1. 複製專案
git clone https://github.com/<your-username>/ntut-iplus-downloader.git
cd ntut-iplus-downloader

# 2. 編譯並封裝成原生 macOS .app
./scripts/build_app.sh

# 3. 啟動應用程式
open build/NTUTiPlusDownloader.app
```

### 執行核心邏輯自我驗證

```bash
swift run NTUTCoreVerifier
```

---

## 專案架構

```text
├── Package.swift
├── DESIGN.md                              # macOS UI 設計規範
├── assets/
│   ├── AppIcon-1024.png                   # 1024x1024 透明圓角圖示
│   └── AppIcon.icns                       # macOS 原生多解析度圖示
├── scripts/
│   └── build_app.sh                       # Release 編譯與 .app 打包腳本
├── Sources/
│   ├── NTUTCore/                          # 獨立核心函式庫（網路、SSO、爬蟲、下載器）
│   │   ├── Models/CourseModels.swift
│   │   ├── Storage/KeychainStore.swift
│   │   ├── Network/NTUTHTTPClient.swift
│   │   ├── Services/NTUTAuthService.swift
│   │   ├── Services/CourseService.swift
│   │   ├── Services/IPlusService.swift
│   │   └── Download/DownloadManager.swift
│   ├── NTUTiPlusApp/                      # 原生 macOS SwiftUI 介面
│   │   ├── NTUTiPlusApp.swift
│   │   ├── Theme/AppTheme.swift
│   │   ├── ViewModels/AppState.swift
│   │   └── Views/
│   │       ├── LoginView.swift
│   │       ├── MainSplitView.swift
│   │       ├── TimetableView.swift
│   │       ├── CourseMaterialsView.swift
│   │       ├── DownloadQueueBar.swift
│   │       └── SettingsView.swift
│   └── NTUTCoreVerifier/                  # 核心解析與邏輯驗證工具
└── Tests/NTUTCoreTests/                   # Swift Testing 單元測試
```

---

## 隱私與安全說明

- 本工具僅直接與國立臺北科技大學官方伺服器（`*.ntut.edu.tw`）通訊，**不會**將任何帳號、密碼、Cookie 或課程資料傳送至任何第三方伺服器。
- 若勾選「記住登入狀態」，帳密僅儲存於您本機的 macOS Keychain，隨時可於設定頁一鍵登出並清除。

## 致謝

- 認證流程、Cookie 過濾與 SCORM 教材解析邏輯參考自開源專案 [NEO-TAT/tat_flutter](https://github.com/NEO-TAT/tat_flutter)。
