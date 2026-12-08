class_name NetRound
extends Node
## 一局的規則：倒數開始、計時、結束時大家一起看結果；主機按「再玩一次」大家一起重來。
## 一個關卡放一個。倒數中和結束後，玩家的輸入都會是 0（動不了）。
##
## 結束一局（主機呼叫，例如在 Zone 的 reached、Stat 的 depleted 接過來）：
##   net_round.end_round("全員逃出！")
## 時間到會發 time_up；沒有人接的話，就用「時間到的訊息」結束。

## 倒數完、開始了（每台都會收到）
signal round_started()
## 結束了（每台都會收到），message 是結果訊息
signal round_ended(message: String)
## 時間到了（只有主機收到；接到這裡可以自己決定誰贏）
signal time_up()

enum Phase { COUNTDOWN, PLAYING, ENDED }

## 開始前倒數幾秒（0＝直接開始）
@export_range(0, 10, 1, "suffix:秒") var countdown: float = 3.0
## 一局幾秒（0＝不限時）
@export_range(0, 600, 1, "suffix:秒") var duration: float = 90.0
## 時間到、而且沒有人接 time_up 時顯示的訊息
@export var time_up_message: String = "時間到！"
## 畫面上方顯示剩幾秒
@export var show_timer: bool = true
## 倒數、剩幾秒、結果的畫面（想換樣子就複製 round_ui.tscn 改好再拉進來）
@export var ui_scene: PackedScene = preload("res://addons/ngdc_net/round/round_ui.tscn")

## 現在在哪個階段（主機設定，每台同步）
var phase: int = Phase.COUNTDOWN:
	set(value):
		if phase == value:
			return
		phase = value
		if phase == Phase.PLAYING:
			round_started.emit()
## 倒數中＝還要幾秒開始；玩的時候＝還剩幾秒（不限時就是過了幾秒）
var time_left: float = 0.0

var _ui: NetRoundUI


func _enter_tree() -> void:
	add_to_group("net_round")


func _init() -> void:
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = ["time_left"]
	sync.on_change = ["phase"]
	add_child(sync)


func _ready() -> void:
	time_left = countdown
	if countdown <= 0.0:
		phase = Phase.PLAYING
		time_left = duration
	_ui = _find_ui()
	if _ui == null and ui_scene != null:
		_ui = ui_scene.instantiate() as NetRoundUI
		add_child(_ui)
	if _ui == null:
		push_warning("[NetRound] 「介面場景」不是 NetRoundUI，畫面上不會有倒數和結果")
		return
	_ui.net_round = self
	round_ended.connect(_ui.show_result)


func _find_ui() -> NetRoundUI:
	for child: Node in get_children():
		if child is NetRoundUI:
			return child as NetRoundUI
	return null


## 現在可以玩嗎（關卡裡沒有 NetRound 就一直可以玩）。from 是場景裡任何一個節點
static func is_playing(from: Node) -> bool:
	var found: NetRound = from.get_tree().get_first_node_in_group("net_round") as NetRound
	return found == null or found.phase == Phase.PLAYING


## 主機用：結束這一局，每台都跳出結果
func end_round(message: String) -> void:
	if not Net.is_host() or phase == Phase.ENDED:
		return
	phase = Phase.ENDED
	Net.emit_everywhere(self, &"round_ended", [message])


func _process(delta: float) -> void:
	if not Net.is_host():
		return
	match phase:
		Phase.COUNTDOWN:
			time_left -= delta
			if time_left <= 0.0:
				time_left = duration
				phase = Phase.PLAYING
		Phase.PLAYING:
			if duration <= 0.0:
				time_left += delta
				return
			time_left -= delta
			if time_left <= 0.0:
				time_left = 0.0
				time_up.emit()
				end_round(time_up_message)                          # 有人在 time_up 裡先結束的話，這行不會再跳一次
