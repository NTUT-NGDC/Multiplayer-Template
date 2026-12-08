class_name NetOverlay
extends CanvasLayer
## Net 的畫面：跳一行字（toast）、「離開房間？」確認框、右上角 Ping 和幀數（F3）、除錯資訊（F9）。Net 自己會建立，不用放進場景。
##
## 樣子在 net_overlay.tscn：打開就能拖位置、改字、改顏色（字型和面板底色在 ui/net_theme.tres）。

## 跳出來的字停幾秒才淡掉
@export_range(0.5, 10, 0.5, "suffix:秒") var toast_seconds: float = 3.0

var _toast_tween: Tween
var _debug_on: bool = false
var _stats_wait: float = 0.0


func _ready() -> void:
	if _toast_tween == null:
		%跳一行字.modulate.a = 0.0
	%Ping幀數.visible = NetConfig.current().show_stats
	%繼續玩.pressed.connect(%離開房間.hide)
	%離開.pressed.connect(func() -> void:
		%離開房間.hide()
		Net.leave("你離開了房間"))


## 畫面上方跳一行字，幾秒後淡掉
func toast(message: String) -> void:
	%跳一行字.text = message
	%跳一行字.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(toast_seconds)
	_toast_tween.tween_property(%跳一行字, "modulate:a", 0.0, 0.6)


## 問「離開房間？」（連線中按 Esc）
func ask_leave() -> void:
	%離開房間.visible = not %離開房間.visible


## 右上角的 Ping 和幀數（F3）
func toggle_stats() -> void:
	%Ping幀數.visible = not %Ping幀數.visible
	_stats_wait = 0.0


## 右上角那行字：客戶端「Ping 18 ms ・ 60 FPS」，主機和一個人玩只有幀數
func stats_text() -> String:
	var fps: String = "%d FPS" % Engine.get_frames_per_second()
	var ping: int = Net.ping()
	return fps if ping < 0 else "Ping %d ms ・ %s" % [ping, fps]


func toggle_debug() -> void:
	_debug_on = not _debug_on
	%連線資訊.visible = _debug_on


func _process(delta: float) -> void:
	if %離開房間.visible and not Net.is_online():
		%離開房間.hide()
	if %Ping幀數.visible:
		_stats_wait -= delta
		if _stats_wait <= 0.0:                                    # 一秒更新 4 次，數字才看得清楚
			_stats_wait = 0.25
			%Ping幀數.text = stats_text()
	if not _debug_on:
		return
	var lines: PackedStringArray = []
	lines.append("F9 連線資訊　我是 %d（%s）" % [Net.my_id(), "主機" if Net.is_host() else "客戶端"])
	if Net.is_online():
		if not Net.is_host():
			lines.append("延遲 %d ms" % Net.ping())
		lines.append("房間 %d 人　埠 %d" % [Net.instance().players.size(), Net.instance().room_port()])
	else:
		lines.append("沒有連線（一個人玩）")
	%連線資訊.text = "\n".join(lines)
