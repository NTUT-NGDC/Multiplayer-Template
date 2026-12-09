class_name SpawnWave
extends Resource
## 波次表的一波設定：等幾秒開始、生什麼、生幾隻、人越多生幾隻、間隔幾秒、生在哪。

enum Place { MARKERS_ORDER, MARKERS_RANDOM, AREA }

## 開始前等幾秒：第一波從一局開始算，之後從上一波開始算
@export_range(0.0, 120.0, 0.1, "suffix:秒") var delay: float = 3.0
## 生什麼（沒放進 WaveSpawner 的「場景」清單時會自動補進去）
@export var scene: PackedScene
## 生幾隻
@export_range(1, 100, 1) var count: int = 3
## 每多一個玩家多生幾隻（第 2 個人起算，四捨五入）。例：count 2、extra 1.0、4 個人 → 5 隻
@export_range(0.0, 10.0, 0.1) var extra_per_player: float = 0.0
## 一隻一隻生，間隔幾秒（0＝同時全部生出來）
@export_range(0.0, 10.0, 0.1, "suffix:秒") var interval: float = 0.5
## 生在哪：底下的 Marker2D 輪流、底下的 Marker2D 隨機，或在範圍裡隨機
@export_enum("底下的點輪流", "底下的點隨機", "範圍裡隨機") var place: int = Place.MARKERS_ORDER


## 依玩家人數計算這一波總共要生幾隻
func total_count(player_count: int) -> int:
	var extra_players: int = maxi(player_count - 1, 0)
	return maxi(1, count + int(round(extra_per_player * float(extra_players))))
