class_name NetConfig
extends Resource
## 連線設定：開始玩哪一關、幾個人、用哪個埠。
## 改專案最上層的 net_config.tres（雙擊後在檢查器改）；沒有這個檔案就用下面的預設值。
##
## 埠是什麼：IP 是哪一棟大樓（哪台電腦），埠是幾號信箱（電腦裡的哪個程式）。
## 一般不用改；同一台電腦想開第二個主機、或 7777 被別的程式占走時才改。

const PATH: String = "res://net_config.tres"

static var _cached: NetConfig

@export_group("關卡")
## 大廳按「開始」之後，大家一起進去的關卡
@export_file("*.tscn") var game_scene: String = ""
## 主機在大廳可以選的地圖：這個資料夾裡的關卡都列出來（檔名 _ 開頭的不列）。空著＝只玩上面那一關
@export_dir var maps_dir: String = ""

@export_group("人數")
## 至少幾個人才能按「開始」（包含主機）
@export_range(1, 64, 1) var min_players: int = 2
## 最多幾個人（包含主機）。主機開房時還可以在「最少～最多」之間再調
@export_range(1, 64, 1) var max_players: int = 16

@export_group("埠（進階）")
## 遊戲連線用的埠（主機的信箱）。開房時也可以在大廳的「進階」改
@export_range(1024, 65535, 1) var game_port: int = 7777
## 找房間用的埠（大家共用的布告欄）。要改的話，所有人的遊戲都要一起改，所以大廳不給改
@export_range(1024, 65535, 1) var discovery_port: int = 7778
## 每秒同步幾次位置。人很多、網路很慢時調低
@export_range(10, 60, 1) var sync_rate: int = 30


## 專案的連線設定（第一次用到時讀檔）
static func current() -> NetConfig:
	if _cached == null:
		if ResourceLoader.exists(PATH):
			_cached = load(PATH) as NetConfig
		if _cached == null:
			_cached = NetConfig.new()
	return _cached
