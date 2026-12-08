class_name NetConfig
extends Resource
## 連線設定：有哪些地圖、幾個人、用哪個埠。
## 改專案最上層的 net_config.tres（雙擊後在檢查器改）；沒有這個檔案就用下面的預設值。
## 連線遊戲的關卡放這裡的「地圖」；game_config.tres 的 Levels 只放大廳（lobby.tscn）。
##
## 埠是什麼：IP 是哪一棟大樓（哪台電腦），埠是幾號信箱（電腦裡的哪個程式）。
## 一般不用改；同一台電腦想開第二個主機、或 7777 被別的程式占走時才改。

const PATH: String = "res://net_config.tres"

static var _cached: NetConfig

@export_group("關卡")
## 地圖：一格拖一個關卡，主機在大廳選一張、按「開始」大家一起進去。第一張是預設的
@export_file("*.tscn") var maps: Array[String] = []
## 地圖資料夾：這個資料夾裡的關卡也列進去，接在上面的後面（關卡編輯器做的地圖；檔名 _ 開頭的不列）。空著＝只用上面的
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

@export_group("畫面")
## 畫面右上角顯示 Ping（客戶端到主機來回幾毫秒）和幀數；玩的時候按 F3 開關
@export var show_stats: bool = true


## 大廳可以選的地圖：「地圖」（找不到的跳過）＋「地圖資料夾」裡的，不重複
func map_paths() -> PackedStringArray:
	var result: PackedStringArray = []
	for file: String in maps:
		var path: String = ResourceUID.uid_to_path(file) if file.begins_with("uid://") else file   # 檢查器拖的可能存成 uid://
		if path != "" and ResourceLoader.exists(path) and not result.has(path):
			result.append(path)
	var dir: String = maps_dir
	if dir != "":
		if not dir.ends_with("/"):
			dir += "/"
		var names: PackedStringArray = ResourceLoader.list_directory(dir)   # 匯出後也找得到（.remap 會自己換回來）
		names.sort()
		for file: String in names:
			var path: String = dir + file
			if file.get_extension() in ["tscn", "scn"] and not file.begins_with("_") and not result.has(path):
				result.append(path)
	return result


## 預設的地圖（大廳一開始選的；沒有地圖＝空字串）
func first_map() -> String:
	var paths: PackedStringArray = map_paths()
	return paths[0] if not paths.is_empty() else ""


## 把這張排到第一張（關卡編輯器的「開房時用這張」），其他的留著
func put_first(path: String) -> void:
	var kept: Array[String] = [path]
	for file: String in maps:
		var other: String = ResourceUID.uid_to_path(file) if file.begins_with("uid://") else file
		if other != path:
			kept.append(file)
	maps = kept


## 專案的連線設定（第一次用到時讀檔）
static func current() -> NetConfig:
	if _cached == null:
		if ResourceLoader.exists(PATH):
			_cached = load(PATH) as NetConfig
		if _cached == null:
			_cached = NetConfig.new()
	return _cached
