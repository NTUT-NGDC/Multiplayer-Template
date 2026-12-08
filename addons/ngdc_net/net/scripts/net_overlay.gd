class_name NetOverlay
extends CanvasLayer
## Net 的畫面：跳一行字（toast）、「離開房間？」確認框、除錯資訊（F9）。Net 自己會建立，不用放進場景。
##
## 樣子在 net_overlay.tscn：打開就能拖位置、改字、改顏色（字型和面板底色在 ui/net_theme.tres）。

## 跳出來的字停幾秒才淡掉
@export_range(0.5, 10, 0.5, "suffix:秒") var toast_seconds: float = 3.0

var _toast_tween: Tween
var _debug_on: bool = false


func _ready() -> void:
	if _toast_tween == null:
		%跳一行字.modulate.a = 0.0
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


func toggle_debug() -> void:
	_debug_on = not _debug_on
	%連線資訊.visible = _debug_on


func _process(_delta: float) -> void:
	if %離開房間.visible and not Net.is_online():
		%離開房間.hide()
	if not _debug_on:
		return
	var lines: PackedStringArray = []
	lines.append("F9 連線資訊　我是 %d（%s）" % [Net.my_id(), "主機" if Net.is_host() else "客戶端"])
	if Net.is_online():
		var peer: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if not Net.is_host():
			var host_peer: ENetPacketPeer = peer.get_peer(1)
			if host_peer != null:
				lines.append("延遲 %d ms" % int(host_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
		lines.append("房間 %d 人　埠 %d" % [Net.instance().players.size(), Net.instance().room_port()])
	else:
		lines.append("沒有連線（一個人玩）")
	%連線資訊.text = "\n".join(lines)
