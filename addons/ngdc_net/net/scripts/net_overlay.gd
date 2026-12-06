class_name NetOverlay
extends CanvasLayer
## Net 的畫面：跳一行字（toast）、「離開房間？」確認框、除錯資訊（F9）。Net 自己會建立，不用放進場景。

var _toast: Label
var _toast_tween: Tween
var _leave_panel: PanelContainer
var _debug: Label
var _debug_on: bool = false


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.position.y = 88
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 22)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.modulate.a = 0.0
	add_child(_toast)
	_debug = Label.new()
	_debug.position = Vector2(8, 640)
	_debug.add_theme_color_override("font_outline_color", Color.BLACK)
	_debug.add_theme_constant_override("outline_size", 4)
	_debug.hide()
	add_child(_debug)
	_build_leave_panel()


## 畫面上方跳一行字，3 秒後淡掉
func toast(message: String) -> void:
	_toast.text = message
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


## 問「離開房間？」（連線中按 Esc）
func ask_leave() -> void:
	_leave_panel.visible = not _leave_panel.visible


func toggle_debug() -> void:
	_debug_on = not _debug_on
	_debug.visible = _debug_on


func _process(_delta: float) -> void:
	if _leave_panel.visible and not Net.is_online():
		_leave_panel.hide()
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
	_debug.text = "\n".join(lines)


func _build_leave_panel() -> void:
	_leave_panel = PanelContainer.new()
	_leave_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_leave_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_leave_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_leave_panel.hide()
	add_child(_leave_panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	_leave_panel.add_child(box)
	var label: Label = Label.new()
	label.text = "離開房間？"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	box.add_child(label)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var stay: Button = Button.new()
	stay.text = "繼續玩"
	stay.pressed.connect(_leave_panel.hide)
	row.add_child(stay)
	var leave: Button = Button.new()
	leave.text = "離開"
	leave.pressed.connect(func() -> void:
		_leave_panel.hide()
		Net.leave("你離開了房間"))
	row.add_child(leave)
