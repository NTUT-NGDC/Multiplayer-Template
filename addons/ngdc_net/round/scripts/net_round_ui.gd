class_name NetRoundUI
extends CanvasLayer
## NetRound 的畫面：倒數「3、2、1、開始！」、剩幾秒、結果和按鈕。NetRound 自己會建立。

var net_round: NetRound

var _center: Label
var _timer: Label
var _result: PanelContainer
var _result_label: Label
var _host_buttons: HBoxContainer
var _wait_label: Label
var _go_time: float = 0.0


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_center = _label(66)
	_center.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_center)
	_timer = _label(33)
	_timer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_timer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_timer.position.y = 12
	add_child(_timer)
	_build_result()


func _process(delta: float) -> void:
	_timer.visible = net_round.show_timer and net_round.phase == NetRound.Phase.PLAYING
	_timer.text = "%d" % ceili(net_round.time_left) if net_round.duration > 0.0 else "%d" % floori(net_round.time_left)
	match net_round.phase:
		NetRound.Phase.COUNTDOWN:
			_center.text = "%d" % ceili(maxf(net_round.time_left, 0.01))
			_go_time = 0.8
		NetRound.Phase.PLAYING:
			_go_time -= delta
			_center.text = "開始！" if _go_time > 0.0 and net_round.countdown > 0.0 else ""
		NetRound.Phase.ENDED:
			_center.text = ""


func show_result(message: String) -> void:
	_result_label.text = message
	_host_buttons.visible = Net.is_host()
	_wait_label.visible = not Net.is_host()
	_result.show()


func _build_result() -> void:
	_result = PanelContainer.new()
	_result.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_result.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_result.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result.custom_minimum_size = Vector2(520, 0)
	_result.hide()
	add_child(_result)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 22)
	_result.add_child(box)
	_result_label = _label(33)
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_result_label)
	_host_buttons = HBoxContainer.new()
	_host_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_host_buttons.add_theme_constant_override("separation", 16)
	box.add_child(_host_buttons)
	_host_buttons.add_child(_button("再玩一次", func() -> void: _replay()))
	_host_buttons.add_child(_button("回大廳", Net.back_to_lobby))
	_wait_label = _label(22)
	_wait_label.text = "等主機選「再玩一次」或「回大廳」"
	box.add_child(_wait_label)


func _replay() -> void:
	if Net.is_online():
		Net.start_game(net_round.get_tree().current_scene.scene_file_path)
	else:
		SceneManager.reload()


func _label(size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 8)
	return label


func _button(text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(action)
	return button
