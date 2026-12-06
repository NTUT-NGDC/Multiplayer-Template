class_name Stat
extends Node
## 數值：氧氣、血量、分數、電量……有上下限、可以每秒自動增減、歸零時發訊號。
## 只有主機能改，每台都會同步、每台都會收到 changed／depleted／filled。
##
## 放哪裡決定是誰的：
##   放在玩家底下＝每個人各自一條（各自的血）
##   放在關卡裡＝大家共用一條（共用的氧氣）
## 改它（主機）：stat.damage(10)、stat.heal(5)、stat.value = 50；也可以在檢查器把別的 signal 連到 damage／heal。
## 顯示：拖一個 StatBar（stat_bar.tscn）進 HUD，指定這個 Stat。

## 數值變了（每台都會收到）
signal changed(value: float)
## 降到最小值了（每台都會收到）
signal depleted()
## 升到最大值了（每台都會收到）
signal filled()

## 顯示用的名字（StatBar 會顯示）
@export var label: String = "氧氣"
## 最小值（降到這裡發 depleted）
@export var min_value: float = 0.0
## 最大值（升到這裡發 filled）
@export var max_value: float = 100.0
## 一開始是多少
@export var start_value: float = 100.0
## 每秒自動加多少（負的就是一直減，例如氧氣 -2）。一局還沒開始或結束了不會變
@export var per_second: float = 0.0

## 現在的值（主機改，每台同步）
var value: float = 0.0:
	set(new_value):
		new_value = clampf(new_value, min_value, max_value)
		if is_equal_approx(new_value, value):
			return
		var old: float = value
		value = new_value
		changed.emit(value)
		if value <= min_value and old > min_value:
			depleted.emit()
		if value >= max_value and old < max_value:
			filled.emit()


func _init() -> void:
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["value"]
	add_child(sync)


func _ready() -> void:
	if Net.is_host():
		value = start_value


func _physics_process(delta: float) -> void:
	if per_second != 0.0 and Net.is_host() and NetRound.is_playing(self):
		value += per_second * delta


## 減少（主機用）
func damage(amount: float = 1.0) -> void:
	if _check_host():
		value -= amount


## 增加（主機用）
func heal(amount: float = 1.0) -> void:
	if _check_host():
		value += amount


## 0～1，顯示用
func ratio() -> float:
	return 0.0 if max_value <= min_value else (value - min_value) / (max_value - min_value)


func is_empty() -> bool:
	return value <= min_value


func _check_host() -> bool:
	return Net.is_host()
