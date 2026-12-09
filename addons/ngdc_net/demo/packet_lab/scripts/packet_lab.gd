extends Control
## 封包實驗室：單機視覺化模擬網路封包的延遲、掉封包、抖動、平順內插與掛號信重寄。
## 不真的連線（不用 Net / ENet / multiplayer），打開 packet_lab.tscn 按 F6 就能直接操作。
## 操作：方向鍵或 WASD 移動主機方塊，空白鍵加 1 分；底下可調整網路參數、模擬速度與預設情境。
##
## 主題課示範順序：
## 1. 按「教室」，速度 0.1x：紙條一直飛，客戶端方塊跟得很緊
## 2. 掉封包拉到 30%：位置一頓一頓，但最後還是對的（下一張就補上）
## 3. 平順關掉：一格一格跳；打開：滑順但慢一點點
## 4. 得分用「一般紙條」，連按空白鍵 10 次：兩邊分數不一樣
## 5. 換「掛號信」再按 10 次：會看到黃色「重寄」，最後分數一樣
## 6. 按「連國外」，勾「顯示真正的位置」：客戶端看到的是影子
##
## 模擬本體在 packet_sim.gd（PacketSim），這個腳本只負責畫面、按鈕與畫圖。

const MOVE_SPEED: float = 300.0
const BOX_SIZE: Vector2 = Vector2(28.0, 28.0)
const ARENA_SIZE: Vector2 = Vector2(248.0, 280.0)
const STATS_INTERVAL: float = 0.5

const PANEL_BG: Color = Color(0.11, 0.12, 0.16, 0.95)
const PANEL_BORDER: Color = Color(1.0, 1.0, 1.0, 0.18)
const ARENA_BG: Color = Color(0.07, 0.08, 0.11, 1.0)
const HOST_COLOR: Color = Color(0.32, 0.78, 0.52, 1.0)
const CLIENT_COLOR: Color = Color(0.35, 0.70, 1.0, 1.0)
const TRUE_POS_FILL: Color = Color(0.32, 0.78, 0.52, 0.22)
const TRUE_POS_BORDER: Color = Color(0.32, 0.78, 0.52, 0.72)
const POS_PACKET_COLOR: Color = Color(0.40, 0.78, 1.0, 1.0)
const SCORE_PACKET_COLOR: Color = Color(1.0, 0.58, 0.18, 1.0)
const RESEND_PACKET_COLOR: Color = Color(1.0, 0.90, 0.22, 1.0)
const LOST_COLOR: Color = Color(0.95, 0.28, 0.28, 1.0)
const LANE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.22)
const TEXT_COLOR: Color = Color(0.92, 0.94, 0.98, 1.0)
const SUBTEXT_COLOR: Color = Color(0.68, 0.72, 0.80, 1.0)
const SCORE_DIFF_COLOR: Color = Color(1.0, 0.52, 0.32, 1.0)

## 模擬本體（測試可讀取）
var sim: PacketSim = PacketSim.new()

var _time_scale: float = 1.0
var _stats_accum: float = 0.0
var _syncing_ui: bool = false

@onready var _view: Control = %View
@onready var _latency_slider: HSlider = %LatencySlider
@onready var _latency_value: Label = %LatencyValue
@onready var _loss_slider: HSlider = %LossSlider
@onready var _loss_value: Label = %LossValue
@onready var _rate_slider: HSlider = %RateSlider
@onready var _rate_value: Label = %RateValue
@onready var _jitter_slider: HSlider = %JitterSlider
@onready var _jitter_value: Label = %JitterValue
@onready var _smooth_check: CheckBox = %SmoothCheck
@onready var _true_pos_check: CheckBox = %TruePosCheck
@onready var _score_mode: OptionButton = %ScoreModeOption
@onready var _speed_1: Button = %Speed1Button
@onready var _speed_025: Button = %Speed025Button
@onready var _speed_01: Button = %Speed01Button
@onready var _preset_class: Button = %PresetClassButton
@onready var _preset_wifi: Button = %PresetWifiButton
@onready var _preset_overseas: Button = %PresetOverseasButton
@onready var _reset_button: Button = %ResetButton
@onready var _stats_label: Label = %StatsLabel


func _enter_tree() -> void:
	add_to_group("no_pause")


func _ready() -> void:
	_score_mode.clear()
	_score_mode.add_item("一般紙條")
	_score_mode.add_item("掛號信")

	sim.host_pos = ARENA_SIZE * 0.5
	sim.reset()

	_view.draw.connect(_draw_view)
	_latency_slider.value_changed.connect(_on_param_changed)
	_loss_slider.value_changed.connect(_on_param_changed)
	_rate_slider.value_changed.connect(_on_param_changed)
	_jitter_slider.value_changed.connect(_on_param_changed)
	_smooth_check.toggled.connect(_on_smooth_toggled)
	_true_pos_check.toggled.connect(func(_on: bool) -> void: _view.queue_redraw())
	_score_mode.item_selected.connect(_on_score_mode_selected)

	_speed_1.pressed.connect(func() -> void: _set_time_scale(1.0))
	_speed_025.pressed.connect(func() -> void: _set_time_scale(0.25))
	_speed_01.pressed.connect(func() -> void: _set_time_scale(0.1))

	_preset_class.pressed.connect(func() -> void: _apply_preset("教室"))
	_preset_wifi.pressed.connect(func() -> void: _apply_preset("Wi-Fi 不穩"))
	_preset_overseas.pressed.connect(func() -> void: _apply_preset("連國外"))
	_reset_button.pressed.connect(_on_reset_pressed)

	_sync_ui_from_sim()
	_set_time_scale(1.0)
	_update_stats_label()
	_view.queue_redraw()


func _process(delta: float) -> void:
	var move_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if move_dir != Vector2.ZERO:
		var half: Vector2 = BOX_SIZE * 0.5
		sim.host_pos += move_dir * MOVE_SPEED * delta
		sim.host_pos.x = clampf(sim.host_pos.x, half.x, ARENA_SIZE.x - half.x)
		sim.host_pos.y = clampf(sim.host_pos.y, half.y, ARENA_SIZE.y - half.y)

	sim.step(delta * _time_scale)
	_view.queue_redraw()

	_stats_accum += delta
	if _stats_accum >= STATS_INTERVAL:
		_stats_accum -= STATS_INTERVAL
		_update_stats_label()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_SPACE or key_event.is_action_pressed("ui_accept"):
				sim.add_score()
				_view.queue_redraw()
				get_viewport().set_input_as_handled()


func _on_param_changed(_value: float) -> void:
	if _syncing_ui:
		return
	sim.latency = _latency_slider.value / 1000.0
	sim.loss = _loss_slider.value / 100.0
	sim.send_rate = _rate_slider.value
	sim.jitter = _jitter_slider.value / 1000.0
	_update_param_labels()


func _on_smooth_toggled(on: bool) -> void:
	if _syncing_ui:
		return
	sim.smooth = on


func _on_score_mode_selected(index: int) -> void:
	if _syncing_ui:
		return
	sim.reliable_score = (index == 1)


func _apply_preset(preset_name: String) -> void:
	sim.apply_preset(preset_name)
	_sync_ui_from_sim()
	_update_stats_label()


func _on_reset_pressed() -> void:
	sim.host_pos = ARENA_SIZE * 0.5
	sim.reset()
	_update_stats_label()
	_view.queue_redraw()


func _set_time_scale(scale_value: float) -> void:
	_time_scale = scale_value
	_speed_1.theme_type_variation = &"PrimaryButton" if is_equal_approx(scale_value, 1.0) else &""
	_speed_025.theme_type_variation = &"PrimaryButton" if is_equal_approx(scale_value, 0.25) else &""
	_speed_01.theme_type_variation = &"PrimaryButton" if is_equal_approx(scale_value, 0.1) else &""


func _sync_ui_from_sim() -> void:
	_syncing_ui = true
	_latency_slider.value = round(sim.latency * 1000.0)
	_loss_slider.value = round(sim.loss * 100.0)
	_rate_slider.value = round(sim.send_rate)
	_jitter_slider.value = round(sim.jitter * 1000.0)
	_smooth_check.button_pressed = sim.smooth
	_score_mode.select(1 if sim.reliable_score else 0)
	_syncing_ui = false
	_update_param_labels()


func _update_param_labels() -> void:
	_latency_value.text = "%d ms" % int(round(sim.latency * 1000.0))
	_loss_value.text = "%d%%" % int(round(sim.loss * 100.0))
	_rate_value.text = "%d 次" % int(round(sim.send_rate))
	_jitter_value.text = "%d ms" % int(round(sim.jitter * 1000.0))


func _update_stats_label() -> void:
	_stats_label.text = "每秒 %d 個封包   掉了 %d 個   Ping %d ms   重寄 %d 次" % [
		sim.sent_last_second,
		sim.lost_total,
		sim.ping(),
		sim.resend_total,
	]


func _draw_view() -> void:
	var view_size: Vector2 = _view.size
	if view_size.x <= 10.0 or view_size.y <= 10.0:
		return

	var font: Font = get_theme_default_font()
	var gap: float = 16.0
	var side_w: float = 280.0
	var net_w: float = maxf(view_size.x - side_w * 2.0 - gap * 2.0, 200.0)
	var h: float = view_size.y

	var host_rect: Rect2 = Rect2(0.0, 0.0, side_w, h)
	var net_rect: Rect2 = Rect2(side_w + gap, 0.0, net_w, h)
	var client_rect: Rect2 = Rect2(side_w + gap + net_w + gap, 0.0, side_w, h)

	_draw_box_panel(host_rect)
	_draw_box_panel(net_rect)
	_draw_box_panel(client_rect)

	var arena_offset: Vector2 = Vector2((side_w - ARENA_SIZE.x) * 0.5, 50.0)
	var host_arena: Rect2 = Rect2(host_rect.position + arena_offset, ARENA_SIZE)
	var client_arena: Rect2 = Rect2(client_rect.position + arena_offset, ARENA_SIZE)

	# 主機框
	_view.draw_string(font, host_rect.position + Vector2(16.0, 34.0), "主機", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, HOST_COLOR)
	_view.draw_string(font, host_rect.position + Vector2(76.0, 34.0), "方向鍵移動 / 空白得分", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SUBTEXT_COLOR)
	_view.draw_rect(host_arena, ARENA_BG, true)
	_view.draw_rect(host_arena, PANEL_BORDER, false, 1.5)
	_draw_square(host_arena.position + sim.host_pos, HOST_COLOR, true)
	_view.draw_string(
		font,
		Vector2(host_rect.position.x + 16.0, host_arena.end.y + 42.0),
		"分數 %d" % sim.host_score,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		33,
		TEXT_COLOR
	)

	# 客戶端框
	_view.draw_string(font, client_rect.position + Vector2(16.0, 34.0), "客戶端", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, CLIENT_COLOR)
	_view.draw_rect(client_arena, ARENA_BG, true)
	_view.draw_rect(client_arena, PANEL_BORDER, false, 1.5)
	if _true_pos_check.button_pressed:
		var true_rect: Rect2 = Rect2(client_arena.position + sim.host_pos - BOX_SIZE * 0.5, BOX_SIZE)
		_view.draw_rect(true_rect, TRUE_POS_FILL, true)
		_view.draw_rect(true_rect, TRUE_POS_BORDER, false, 2.0)
	var cpos: Vector2 = sim.client_pos()
	cpos.x = clampf(cpos.x, BOX_SIZE.x * 0.5, ARENA_SIZE.x - BOX_SIZE.x * 0.5)
	cpos.y = clampf(cpos.y, BOX_SIZE.y * 0.5, ARENA_SIZE.y - BOX_SIZE.y * 0.5)
	_draw_square(client_arena.position + cpos, CLIENT_COLOR, true)
	var client_score_color: Color = TEXT_COLOR if sim.client_score == sim.host_score else SCORE_DIFF_COLOR
	_view.draw_string(
		font,
		Vector2(client_rect.position.x + 16.0, client_arena.end.y + 42.0),
		"分數 %d" % sim.client_score,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		33,
		client_score_color
	)

	# 中間網路區
	_draw_network(net_rect, font)


func _draw_box_panel(rect: Rect2) -> void:
	_view.draw_rect(rect, PANEL_BG, true)
	_view.draw_rect(rect, PANEL_BORDER, false, 2.0)


func _draw_square(center: Vector2, color: Color, filled: bool) -> void:
	var rect: Rect2 = Rect2(center - BOX_SIZE * 0.5, BOX_SIZE)
	_view.draw_rect(rect, color, filled)
	_view.draw_rect(rect, Color(1.0, 1.0, 1.0, 0.55), false, 1.5)


func _draw_network(net_rect: Rect2, font: Font) -> void:
	var lane_left: float = net_rect.position.x + 32.0
	var lane_right: float = net_rect.end.x - 32.0
	var lane_w: float = maxf(lane_right - lane_left, 40.0)
	var pos_y: float = net_rect.position.y + net_rect.size.y * 0.33
	var score_y: float = net_rect.position.y + net_rect.size.y * 0.72

	_view.draw_string(font, Vector2(lane_left, pos_y - 36.0), "位置紙條（一直傳，掉了下一張就補上）", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, POS_PACKET_COLOR)
	_draw_lane_arrow(Vector2(lane_left, pos_y), Vector2(lane_right, pos_y))

	_view.draw_string(font, Vector2(lane_left, score_y - 36.0), "得分紙條（只傳一次）", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, SCORE_PACKET_COLOR)
	_draw_lane_arrow(Vector2(lane_left, score_y), Vector2(lane_right, score_y))

	for p: PacketSim.Packet in sim.packets:
		var prog: float = sim.progress(p)
		var x: float = lane_left + lane_w * prog
		var y: float = pos_y if p.kind == PacketSim.KIND_POS else score_y

		if sim.is_lost_stopped(p):
			var half_x: float = 8.0 if p.kind == PacketSim.KIND_POS else 12.0
			_draw_red_cross(Vector2(x, y), half_x)
		elif p.kind == PacketSim.KIND_POS:
			_view.draw_circle(Vector2(x, y), 6.0, POS_PACKET_COLOR)
		else:
			var dot_color: Color = RESEND_PACKET_COLOR if p.resend else SCORE_PACKET_COLOR
			_view.draw_circle(Vector2(x, y), 12.0, dot_color)
			_view.draw_arc(Vector2(x, y), 12.0, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.6), 1.5)
			if p.resend:
				_view.draw_string(font, Vector2(x - 22.0, y - 18.0), "重寄", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, RESEND_PACKET_COLOR)


func _draw_lane_arrow(from: Vector2, to: Vector2) -> void:
	_view.draw_line(from, to, LANE_COLOR, 2.0)
	_view.draw_line(to, to + Vector2(-10.0, -6.0), LANE_COLOR, 2.0)
	_view.draw_line(to, to + Vector2(-10.0, 6.0), LANE_COLOR, 2.0)


func _draw_red_cross(center: Vector2, half_size: float) -> void:
	_view.draw_line(center + Vector2(-half_size, -half_size), center + Vector2(half_size, half_size), LOST_COLOR, 3.5)
	_view.draw_line(center + Vector2(half_size, -half_size), center + Vector2(-half_size, half_size), LOST_COLOR, 3.5)
