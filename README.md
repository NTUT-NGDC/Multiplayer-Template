# NGDC 連線積木（Multiplayer-Template）

北科遊戲研究社「每週交流會」第 5 週：**網路連線**。

這個 repo ＝ [起手包 Godot-GameJam-Tools](https://github.com/NTUT-NGDC/Godot-GameJam-Tools) ＋ 連線積木（`addons/ngdc_net/`）＋ 兩個範例遊戲：競爭的「鬼抓人」（`examples/tag/`）、合作的「一起過關」（`examples/coop/`）。區域網路、2 人到全場十幾人一起玩；積木拖進場景、改檢查器就能用。

## 📖 學員手冊

**👉 [交流會學員手冊（Notion）](https://app.notion.com/p/2949b83c066846079f3a609f8808d513?source=copy_link)**

操作步驟、想玩法、匯出上傳、常見問題都在手冊裡，上課時打開 W5 網路連線那一頁照著做就好。

## 需要準備

| 項目 | 版本 | 說明 |
| --- | --- | --- |
| Godot | **4.7.2**（標準版，非 .NET） | [下載頁面](https://godotengine.org/download/archive/4.7.2-stable/)。請用這個版本 |
| Godot 匯出模板 | 4.7.2 | 匯出 **Windows** 版需要，在 Godot 裡「編輯器 → 管理匯出模板」下載 |
| Radmin VPN | | **社課當天不用裝**（學校網路擋 Radmin）。回家想跟不在同一個網路的朋友一起測才裝，大家加入同一個 Radmin 網路 |

> 這週只能玩**區域網路**，而且**網頁版不能連線**，成果請匯出 Windows 版。社課當天用**學校電腦**，大家連同一個內網就找得到房間。

## 開始

1. 按上方綠色的 **Use this template → Create a new repository** 開自己的 repo（這週不強制分組，可以一個人做）
2. clone 下來，用 Godot 匯入 `project.godot`
3. 先一個人測：打開 `examples/tag/levels/tag.tscn` 按 `F6`，再按 **Enter**，第二個人（2P）就加入。1P 用 WASD 移動、空白鍵衝刺、E 開關門；2P 用方向鍵、右 Ctrl、Enter。想玩炸彈版：TagRules 的「規則」改成「炸彈」
4. 再測連線：選單 **除錯 → 自訂執行實例** → 打勾「啟用多個實例」，數量填 2，按 `F5`。每個視窗都會到標題 → 開始遊戲 → **大廳**。一個按「開房」，另一個在清單點房間加入，主機按「開始」（大廳裡按「＋同一台電腦第二個人」，每個視窗都能多一個 2P）
5. 玩一局鬼抓人，再看 [examples/tag/README.md](examples/tag/README.md)「不寫程式可以改什麼」。合作的平台範例「一起過關」：打開 `examples/coop/levels/coop.tscn` 按 `F6`（[README](examples/coop/README.md)）
   兩個範例都有**關卡編輯器**（`map_editor/map_editor.tscn` 按 `F6`）：畫地圖、放機關、改規則，存了就是一關
6. 填 **[docs/game_overview.md](docs/game_overview.md)**：一句話、「我的動作會改變別人的什麼？」、規則表、訊息設計表

第一次開遊戲 Windows 防火牆會跳出來：按**允許**，私人和公用都要勾。

## 連線積木

說明在 **[addons/ngdc_net/README.md](addons/ngdc_net/README.md)**：大廳、玩家、數值（Stat）、互動、區域、重生、巡邏怪、計分、一局的規則、同步、只在主機跑、生成。

重點：**規則和結果在主機，手感和特效在每台自己**。角色讀 `PlayerInput`，不要直接讀 `Input`。

## 做自己的遊戲

| 想改什麼 | 改哪裡 |
| --- | --- |
| 遊戲名稱、製作名單 | 雙擊 **`game_config.tres`**（Levels 保持大廳 `lobby.tscn`，不要拿掉） |
| 大廳按「開始」進哪一關、可以選哪些地圖（地圖資料夾）、最少／最多幾人 | 雙擊 **`net_config.tres`** |
| 從範例改 | 直接在 `examples/tag/`、`examples/coop/` 裡改，或用範例的關卡編輯器做新的一關 |
| 自己做一關 | 在 `levels/` 做，放 PlayerSpawner、NetRound，再把 `net_config.tres` 的關卡換成它 |
| 音效、畫面震動 | `core/game_feel/`：拖到任何東西底下，選要跟著哪個訊號（[README](core/game_feel/README.md)） |

一個人玩也可以測：直接開關卡場景按 `F6`，自己就是主機；按 Enter 或右 Ctrl 加入 2P。

## 上傳作品

1. 「專案 → 匯出」，選 **Windows**，按「匯出專案」，存到 `build/game.exe`
2. 把 `build/game.exe` 壓成 zip，上傳到 itch.io（Kind of project 選 **Downloadable**），再提交到社團的 Jam：

**🎮 [115-1 北科遊戲研究社交流會作品集](https://itch.io/jam/ntut-ngdc-meetup-115-1)**

## 資料夾

| 資料夾 | 內容 |
| --- | --- |
| `core/` | 起手包，**不要改**（更新時整包換） |
| `addons/ngdc_net/` | 連線積木，**不要改**（更新時整包換） |
| `examples/tag/`、`examples/coop/` | 範例：鬼抓人（競爭、俯視角）、一起過關（合作、平台），從範例改的話直接在裡面改 |
| `features/`、`levels/`、`shared/` | 你們自己的東西 |
| `docs/` | 遊戲概要、協作規則、給 AI 的說明 |

## 用 AI 的話

`CLAUDE.md`、`AGENTS.md`、`GEMINI.md` 會讓 AI 讀到 **[docs/ai_guide.md](docs/ai_guide.md)**，裡面寫了連線的規則和積木。下指令時把規則表、訊息設計表一起貼給它，例如：

> 專案有連線積木（先看 `addons/ngdc_net/README.md`）。在 `features/leak/` 做一個漏洞：放 Interactable 長按 3 秒修好；沒修好時關卡裡的氧氣 Stat 每秒多扣 1。只在主機判斷，不要直接讀 Input，不要改 addons。

想幫忙開發：看 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 授權

- 字型：俐方體 11 號（Cubic 11），SIL Open Font License 1.1，`core/fonts/Cubic_11_OFL.txt`
- 內建音效：自己合成的 CC0，`core/game_feel/sounds/CREDITS.md`
