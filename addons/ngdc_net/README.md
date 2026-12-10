# NGDC 連線積木（`addons/ngdc_net/`）

區域網路多人遊戲（2 人到全場十幾人）。**通訊的部分已經寫好了，你們要設計的是「傳什麼」。**

已經用起手包開好 repo 的組：把整個 `addons/ngdc_net/` 資料夾複製到你們的 `addons/` 就能用（不用改 `project.godot`），再把 `lobby.tscn` 放進 `game_config.tres` 的 Levels（**只放它**）、複製一份 `net_config.tres` 到專案最上層，關卡拖進它的「地圖」。

## 連線怎麼運作：主機說了算

```
你的電腦（客戶端）                 主機（也是一個玩家）                  其他人
自己的角色自己算 ──位置──────▶  裁判：規則、分數、誰抓到誰、門、怪 ──▶  只顯示結果
按鍵 ──輸入──────────────────▶  （互動、按鈕用）
                                「抓到了！」──事件────────────────▶  每台自己播音效、震畫面
```

- **自己的角色自己算**：移動、跳、衝刺、彈跳墊、傳送門都在操作那隻角色的電腦算，按下去馬上動；位置再傳給大家（別人的角色在你畫面上會平順地補動畫，大約晚 0.05 秒；Wi-Fi 不穩時自動多等一點，最多 0.25 秒）
- **其他事主機說了算**：分數、勝負、誰抓到誰、門、生怪、亂數只在主機判斷。所以加規則就像寫單人遊戲：寫在主機上就好，積木會幫你同步
- **手感和特效在本機**：音效、震動、粒子每台自己播
- 角色**不要直接讀 `Input`**，讀 `PlayerInput`（不然主機會用主機的鍵盤去動別人的角色）

## 開房、加入

1. 標題按「開始遊戲」→ **大廳**：輸入名字
2. 一個人按「**開房**」當主機；其他人在「找到的房間」點一下加入
3. 找不到房間：輸入主機大廳上顯示的 IP（例：`192.168.0.18`；回家用 Radmin 測的話，打 26 開頭的 Radmin IP）
4. 主機在「地圖」選一張（`net_config.tres` 的「地圖」和「地圖資料夾」裡的關卡，第一張是預設的；只有一張就不用選），按「**開始**」大家一起進去
5. 一局結束：主機按「再玩一次」或「回大廳」。遊戲中才加入的人會在大廳等，下一局一起進去

連線中按 **Esc** 是「離開房間」（連線遊戲不能暫停）；**F9** 看連線資訊（我的編號、延遲、人數）；右上角是 **Ping 和幀數**（**F3** 開關，`net_config.tres` 可以預設關掉）。

### 同一台電腦兩個人（2P）

一個視窗裡兩個人玩，測規則最快，也可以拿來做「同一台鍵盤兩個人」的遊戲。

| | 移動 | 互動 | 動作／跳 |
| --- | --- | --- | --- |
| 只有一個人 | WASD 或方向鍵 | E | 空白鍵、J |
| 1P | WASD | E | 空白鍵、J |
| 2P | 方向鍵 | Enter | 右 Ctrl |

- **單機（F6）**：按 Enter 或右 Ctrl，2P 就加入
- **大廳**：房間裡按「＋同一台電腦第二個人」。主機和加入的人都能加（兩台電腦各兩人＝4 人）；2P 算在人數上限裡，人滿就加不了；本人離開，2P 一起離開
- 2P 的編號是負的（`-自己的編號`）。找「這台電腦的玩家」用 `player.is_me()` 或 `Net.is_local(id)`，**不要用 `id == Net.my_id()`**，不然 2P 會被當成別人
- 鏡頭：起手包的 `follow_camera.tscn`「跟隨群組」填 `local_view`，有 2P 時會照在兩個人中間
- 你們的遊戲不用改：角色讀 `PlayerInput`，就自動支援 2P

### 怎麼測

- **平常**：F6＋Enter 加 2P，單機雙人測規則（沒連線時自己就是主機）
- **連線**：找鄰座用兩台電腦，一個開房、一個加入。同一台電腦沒有延遲，有些問題只有真的隔著網路才看得到
- 想在一台電腦多開也可以（Godot 選單 **除錯 → 自訂執行實例** → 啟用多個實例），但視窗疊在一起不好操作，不建議

### 找不到房間、連不上

| 狀況 | 怎麼辦 |
| --- | --- |
| 第一次開遊戲跳出 Windows 防火牆 | 按「允許」，**私人和公用都要勾** |
| 清單一直是空的 | 手動輸入主機大廳顯示的 IP：同一個內網打內網 IP（像 `192.168.x.x`），用 Radmin 的打 26 開頭的 |
| 開不了房：埠被占用 | 打開「進階」換一個埠（例 7800），加入的人打 `IP:7800` |
| 連不上 | 主機有沒有開房、防火牆有沒有允許、是不是在同一個網路（社課當天用學校電腦連同一個內網；不在同一個網路的人要裝 Radmin 加入同一個 Radmin 網路，學校網路不能用 Radmin） |

## 積木

| 積木 | 拖哪個 | 做什麼 | 常用的 |
| --- | --- | --- | --- |
| 玩家出生 | `player/player_spawner.tscn` | 每個人生一隻「玩家場景」；底下的 Marker2D 是出生點，人多時自動排開。「單機測試假人」填幾個，F6 時就多幾個不會動的假人（連線時不會出現） | 玩家場景、單機測試假人、`get_player(id)` |
| 玩家（俯視角） | `player/top_down_player.tscn` | 八方向走（自己的角色自己算，按下去馬上動）；顏色和名字照大廳 | `is_me()`、`role`、`peer_id`、`teleport(位置)`、`is_simulated()` |
| 玩家（平台） | `player/platform_player.tscn` | 左右＋跳，土狼時間、跳躍緩衝；站在別人頭上會跟著他走 | 同上；手感在 Mover 調 |
| 數值 | `stat/stat.tscn` | 氧氣、血量、分數；上下限、每秒增減 | `damage()`、`heal()`；signal `changed`、`depleted`、`filled` |
| 數值條 | `stat/stat_bar.tscn` | 顯示一個 Stat（放 HUD） | 檢查器指定 Stat |
| 互動 | `interact/interactable.tscn` | 走過去按 E 或長按；需要幾個人、限定角色 | signal `completed(by)` |
| 區域 | `zone/zone.tscn` | 誰進來、幾個人（壓力板、終點、安全區） | signal `reached`、`count_changed`；需要 0 人＝全部玩家 |
| 重生 | `respawn/respawner.tscn` | 掉下去或被打到（`kill(玩家)`）過幾秒復活：從重生旗，或從站在地上的隊友頭上掉下來（像 Pico Park）；等復活時看不見、碰不到 | 在哪裡復活、過幾秒、掉到多低算掉下去；signal `died`、`respawned` |
| 重生旗 | `respawn/checkpoint.tscn` | 有人碰到就插起來，之後從最後插的那支復活 | signal `activated(by)` |
| 巡邏怪（平台） | `patrol/patrol_enemy.tscn` | 左右走，撞牆或走到邊緣就回頭；玩家穿得過它 | 速度、往哪走；signal `touched_player(玩家)` 連到 Respawner 的 `kill` |
| 撿東西 | `pickup/pickup.tscn` | 碰到就撿走，兩個人同時碰到只有一個拿到；過幾秒在原地、底下的 Marker2D 其中一個、或範圍裡隨機重生 | 加幾分（有計分板就自動加）、幾秒後重生、重生在哪；signal `picked(玩家)` 接道具效果 |
| 彈跳板 | `bounce/bounce_pad.tscn` | 碰到就彈出去；轉 90 度就往旁邊彈（俯視角也能用） | 力道、方向；signal `bounced` |
| 傳送門 | `portal/portal.tscn` | 走進去從另一個出來：「第幾組」填一樣的兩個互通；剛傳過來的不會被傳回去 | 第幾組、傳到哪（單向：指另一個門或 Marker2D）、保留速度；signal `teleported` |
| 計分 | `score/scoreboard.tscn` | 每個人的分數，右上角排行；幾分就贏、時間到宣布最高分 | `add(玩家)` 加 1 分、`subtract(玩家)` 扣 1 分、`add(玩家, 5)`；signal `score_changed` |
| 一局的規則 | `round/net_round.tscn` | 倒數、計時、結果畫面、再玩一次 | `end_round("訊息")`；signal `round_started`、`time_up` |
| 同步 | 新增節點 `NetSync` | 檢查器填爸爸要同步的屬性：「每幀傳」「變了才傳」；「平順」（預設開）讓客戶端的位置在兩次同步之間補動畫，不會一格一格跳 | 子節點的屬性打 `子節點:屬性` |
| 只在主機跑 | `host_only/host_only.tscn` | 底下的東西（敵人 AI、生怪、亂數）只在主機跑 | |
| 生成 | `spawn/net_spawner.tscn` | 主機生的東西每台都出現 | `spawn(場景, 位置)` |
| 波次表 | `spawn/wave_spawner.tscn` | 第幾秒來幾隻怪、人越多生越多 | 波次表、場上上限；signal `wave_started`、`all_cleared` |
| 繩子 | `link/net_rope.tscn` | 綁住兩端（玩家、箱子或釘子），拉超過長度才會把兩邊拉回來 | 兩端節點／第幾個玩家、長度、力道、開關 |
| 搬運／一起抬 | `link/carryable.tscn` | 按 E 搬東西帶著走、丟出去，或是要好幾個人一起才抬得動 | 需要幾個人、變慢倍率、丟出速度、大小、字；signal `picked_up`、`dropped` |

每個積木的檢查器欄位都有中文說明（滑鼠停在欄位名字上）。

### 波次表 `WaveSpawner`

合作守點或打怪關卡不想自己寫計時器時，直接把 `spawn/wave_spawner.tscn` 拖進關卡、底下放幾個 `Marker2D` 當出生點，在檢查器的「波次表」新增幾筆 `SpawnWave` 填好「開始前等幾秒」「生什麼」「生幾隻」「每多一個玩家多生幾隻」就好（沒有 `Marker2D` 或選「範圍裡隨機」時，會在自己周圍 `area` 內隨機生）。
- 兩個訊號：`wave_started(第幾波)` 在每波開始時每台都會收到；「最後一波之後」選「停止」時，全部生完而且場上一隻都不剩會發一次 `all_cleared()`，可以直接連到 `NetRound.end_round` 當成過關
- 示範關卡：`addons/ngdc_net/demo/wave/wave_demo.tscn`（打開按 `F6` 就能玩）

### 物理連結（繩子 `NetRope`、搬運 `Carryable`）

想做「兩個人被繩子綁在一起」「把箱子綁在釘子上」「搬傢俱／大家一起抬沙發」時，直接拖這兩個積木進關卡：
- **繩子 `NetRope`（`link/net_rope.tscn`）**：超過設定的長度才拉（鬆的時候會往下垂、拉緊會偏紅）。A／B 兩端可以指定關卡裡的節點（箱子、牆上的點），或是填「第幾個玩家」（不是 0 就會照大廳順序找玩家，含 2P 和假人）；兩格都留空的那一端就是「釘子」，固定在繩子節點自己的位置。主機把「啟用」關掉時，每台都會同步剪斷
- **搬運與一起抬 `Carryable`（`link/carryable.tscn`）**：同一個積木有兩種模式，看「要幾個人才抬得動」（`players_needed`）：
  - **1（搬運）**：靠近按 `E` 舉到頭上帶著走（速度會變慢），再按 `E` 放下；移動中放下會往前丟出去
  - **2 以上（一起抬）**：大家靠近各自按 `E` 抓住；人數不夠抬不動（抓著的人會被拴在箱子旁），人數湊齊了就會跟著大家一起走；有人放手或死掉變回不夠人時就停下來
  - 兩個訊號：`picked_up(by)` 在搬起來或一起抬人數剛好湊齊時每台收到，`dropped()` 在放下或人數不夠時每台收到
  - **平台關卡**勾「平台（有重力）」`side_view`：箱子會掉下來、可以站上去；搬起來和一起抬都舉在頭上，往前丟會是拋物線
- **已知限制**：主機看到別人的位置會晚一點點，所以客戶端搬的東西放下時，可能落在「稍微後面」一點；一起抬時會有一點拖。教室內網延遲很小，看不太出來
- 示範關卡：俯視角 `addons/ngdc_net/demo/link/link_demo.tscn`、平台版 `addons/ngdc_net/demo/link/link_platform_demo.tscn`（打開按 `F6` 就能玩；按 `Enter` 加入 2P 就能試玩家繩子和一起抬沙發進卡車）

### 怎麼接起來（不寫程式）

在檢查器的「節點」分頁把 signal 連到別的節點的方法。例：

- 兩個人站上壓力板，門就開：Zone 的「需要幾個人」填 2，`reached` 連到門的 `open`
- 長按 3 秒修好漏洞：Interactable「方式」選長按、「長按幾秒」填 3，`completed` 連到漏洞的 `queue_free`
- 氧氣用完就輸：Stat（掛在關卡裡＝大家共用）「每秒自動加」填 -2，`depleted` 連到 NetRound 的 `end_round`（訊息在「額外的呼叫參數」填「氧氣用完了」）
- 全員到終點就贏：Zone「需要幾個人」填 0（全部玩家），`reached` 連到 NetRound 的 `end_round`
- 碰到怪就死、過 2 秒復活：巡邏怪的 `touched_player` 連到 Respawner 的 `kill`
- 碰到得分區加 1 分：Zone 的 `entered` 連到 ScoreBoard 的 `add`；被怪碰到扣 1 分：巡邏怪的 `touched_player` 連到 ScoreBoard 的 `subtract`

### 改介面的樣子

介面都是真的場景，打開就能拖位置、改字的大小和顏色：

| 介面 | 場景 |
| --- | --- |
| 大廳 | `lobby/lobby.tscn`（「一個房間」「一個玩家」是樣本，有幾間房、幾個人就複製幾份） |
| 倒數、剩幾秒、結果和「再玩一次」 | `round/round_ui.tscn`（想某一關換樣子：複製一份，拉進 NetRound 的「介面場景」） |
| 跳一行字、「離開房間？」、右上角 Ping 和幀數、F9 連線資訊 | `net/net_overlay.tscn` |
| 排行榜 | `score/scoreboard.tscn`（「一行」是樣本，每個玩家複製一份） |
| 數值條 | `stat/stat_bar.tscn` |

名字前面有 `%` 的節點程式會用到，不要改名字、不要刪；其他的可以隨便加、隨便改。
字型、面板底色、字的外框統一在 `ui/net_theme.tres`：改一次，用這個主題的介面一起變。只想某一張地圖換樣子：用範例編輯器的「介面」頁，什麼都不選，改「整體主題」，跟地圖一起存。
提示字：HUD 底下的 Label 掛 `ui/scripts/fade_hint.gd`（FadeHint），一局開始時出現、幾秒後淡掉。
自己做關卡編輯器的話：「規則」這種改檢查器數值的頁用 `editor/net_settings_page.gd`（NetSettingsPage）；「介面」頁（看得到畫面、拖拉、拖四個角或四邊改大小、改字和顏色、加文字／面板／圖片、整體主題）用 `editor/net_ui_page.gd`（NetUiPage），地圖存改動、做關卡時套上去用 `editor/net_ui_layout.gd`（NetUiLayout）；地圖上放金幣、彈跳板、傳送門用 `editor/net_gadgets.gd`（NetGadgets：種類、欄位、大小、怎麼畫、傳送門配對）和右邊的面板 `editor/net_gadget_panel.gd`（NetGadgetPanel）。用法都寫在檔案最上面。

## 寫程式的話

```gdscript
Net.is_host()                 # 我是不是主機（沒連線、一個人玩也是 true）
Net.my_id()                   # 我的編號（主機是 1）；同一台的 2P 是 -Net.my_id()
Net.is_local(id)              # 這個玩家是不是在這台電腦上玩（我或 2P）
Net.add_guest()               # 同一台電腦加 2P；Net.remove_guest()、Net.has_guest()
Net.player_name(id)           # 名字；Net.player_color(id) 顏色
Net.game_player_ids()         # 這一局有哪些人
Net.send("撿到金幣", {"who": 2})   # 每台都會收到 Net.instance().event(名字, 資料, 誰發的)
player.is_me()                # 這隻是不是這台電腦在操作的（2P 也算）；player.is_guest() 是不是 2P
player.input.move             # 方向；input.jump_pressed()、input.action_pressed()、input.interact_held
```

- **會影響結果的事只在主機做**：開頭寫 `if not Net.is_host(): return`，或放在 HostOnly 底下
- 要讓大家看到的值：放進 NetSync（或用 Stat）；只發生一次的事：`Net.send()`
- 主機判斷好了要每台都發同一個 signal：`Net.emit_everywhere(節點, &"signal 名字", [參數])`
- 移動玩家用 `player.teleport(位置)`，不要直接改 `position`（物理引擎會蓋回去）；主機呼叫也可以，會通知操作他的那台
- 自己寫會**改角色速度**的東西（衝刺、擊退、加速帶）：在 `player.is_simulated()` 是 true 的那台改 `linear_velocity`（角色的移動在那台算，主機改了會被蓋回去）
- 不用寫 `@rpc`。做不到的話跟社長說，可能是積木要補的地方

## 設計：先填兩張表

開工前跟 `docs/game_overview.md` 一起填，也可以直接貼給 AI。

**規則表：當 X，如果 Y，就 Z**

| 當（訊號） | 如果（條件） | 就（動作） |
| --- | --- | --- |
| 兩個人站在壓力板上 | | 門打開 |
| 有人長按漏洞 3 秒 | | 漏洞消失 |
| 氧氣歸零 | | 遊戲結束 |

**訊息設計表：傳什麼**

| 訊息 | 誰發 | 誰說了算 | 內容 | 多久一次 | 每台都要有反應嗎？ |
| --- | --- | --- | --- | --- | --- |
| 玩家位置 | 操作的那台（按下去馬上動） | 操作的那台；撞到、抓到這些規則還是主機判斷 | x, y | 每幀（NetSync 每幀傳） | 是 |
| 撿到金幣 | 主機 | 主機 | 誰、哪顆 | 發生時（Net.send） | 是（音效） |
| 被撞到 | 主機 | 主機 | 誰 | 發生時（Net.send） | 只有被撞的人震畫面 |

## 封包實驗室

打開 `addons/ngdc_net/demo/packet_lab/packet_lab.tscn` 按 `F6`（不用連線，一個人就能玩）。
用方向鍵或 WASD 移動主機方塊、空白鍵加分，底下可調延遲、掉封包、每秒傳送次數、抖動、平順內插、得分方式（一般紙條／掛號信）、模擬速度與預設情境（教室／Wi-Fi 不穩／連國外）。
示範順序：切「教室」與 0.1x 看紙條飛行 → 調高掉封包看位置補回 → 切平順看補間差異 → 比較一般紙條與掛號信得分 → 切「連國外」並勾「顯示真正的位置」看延遲影子。

## 測試

```
godot --headless --path . res://addons/ngdc_net/tests/net_test.tscn         # 主機＋客戶端：找房間、加入、事件、同步、輸入、互動、區域
godot --headless --path . res://addons/ngdc_net/tests/late_join_test.tscn   # 遊戲中加入，下一局一起進去
godot --headless --path . res://addons/ngdc_net/tests/host_leave_test.tscn  # 主機離開（按離開、關視窗、當機），客戶端自己回大廳
godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/packet_lab_test.tscn # 封包實驗室模擬規則與場景測試
godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/wave_test.tscn       # 波次表：間隔、人數倍率、場上上限、倒數、清光、示範關卡
godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/link_test.tscn       # 物理連結：繩子、搬運、放下、一起抬、死掉放手、示範關卡
godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/link_platform_test.tscn # 物理連結平台版：重力、站箱子、拋丟、一起抬、示範關卡
```
