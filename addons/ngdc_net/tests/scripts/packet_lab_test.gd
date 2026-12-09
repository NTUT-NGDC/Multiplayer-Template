extends Node
## 封包實驗室測試（PacketSim 模擬規則 1～6 ＋ 場景煙霧測試 7）。
##   godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/packet_lab_test.tscn

const LAB_SCENE: PackedScene = preload("res://addons/ngdc_net/demo/packet_lab/packet_lab.tscn")

var _passes: int = 0
var _fails: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_no_loss_score()
	_test_unreliable_score_loss()
	_test_reliable_score_resend()
	_test_smooth_interpolation()
	_test_unsmooth_latest()
	_test_out_of_order_no_rewind()
	await _test_scene_smoke()
	_finish()


## 1. loss = 0、送 20 分、跑到全部抵達：client_score == host_score == 20
func _test_no_loss_score() -> void:
	var sim: PacketSim = PacketSim.new(101)
	sim.latency = 0.08
	sim.loss = 0.0
	sim.jitter = 0.0
	sim.reliable_score = false
	for _i: int in range(20):
		sim.add_score()
		sim.step(0.02)
	for _i: int in range(60):
		sim.step(1.0 / 60.0)
	_check(
		sim.client_score == 20 and sim.host_score == 20,
		"1. 無掉包送 20 分全部抵達（主機 %d、客戶端 %d）" % [sim.host_score, sim.client_score]
	)


## 2. loss = 0.5、reliable_score = false、送 100 分：client_score < host_score
func _test_unreliable_score_loss() -> void:
	var sim: PacketSim = PacketSim.new(202)
	sim.latency = 0.08
	sim.loss = 0.5
	sim.jitter = 0.0
	sim.reliable_score = false
	for _i: int in range(100):
		sim.add_score()
		sim.step(0.01)
	for _i: int in range(120):
		sim.step(1.0 / 60.0)
	_check(
		sim.host_score == 100 and sim.client_score < sim.host_score,
		"2. 掉包 50%% 一般紙條送 100 分有掉分（主機 %d、客戶端 %d）" % [sim.host_score, sim.client_score]
	)


## 3. 同上但 reliable_score = true，跑夠久（模擬 10 秒）：client_score == host_score，resend_total > 0
func _test_reliable_score_resend() -> void:
	var sim: PacketSim = PacketSim.new(303)
	sim.latency = 0.08
	sim.loss = 0.5
	sim.jitter = 0.0
	sim.reliable_score = true
	for _i: int in range(100):
		sim.add_score()
		sim.step(0.01)
	for _i: int in range(600):
		sim.step(1.0 / 60.0)
	_check(
		sim.client_score == sim.host_score and sim.host_score == 100 and sim.resend_total > 0,
		"3. 掉包 50%% 掛號信重寄後全到（主機 %d、客戶端 %d、重寄 %d）" % [sim.host_score, sim.client_score, sim.resend_total]
	)


## 4. smooth = true、主機往右等速移動：連續幾幀 client_pos().x 不會倒退、也不會一幀跳超過一張紙條的距離
func _test_smooth_interpolation() -> void:
	var sim: PacketSim = PacketSim.new(404)
	sim.latency = 0.08
	sim.loss = 0.0
	sim.send_rate = 30.0
	sim.jitter = 0.0
	sim.smooth = true
	sim.host_pos = Vector2(0.0, 100.0)
	sim.reset()

	var speed: float = 300.0
	var dt: float = 1.0 / 60.0
	var max_packet_step: float = speed / sim.send_rate # 10 px
	var prev_x: float = sim.client_pos().x
	var rewound: bool = false
	var jumped_too_far: bool = false
	var moved_frames: int = 0

	for _i: int in range(180):
		sim.host_pos.x += speed * dt
		sim.step(dt)
		var cur_x: float = sim.client_pos().x
		var dx: float = cur_x - prev_x
		if dx < -0.001:
			rewound = true
		if dx > max_packet_step + 0.001:
			jumped_too_far = true
		if dx > 0.001:
			moved_frames += 1
		prev_x = cur_x

	_check(
		not rewound and not jumped_too_far and moved_frames > 30,
		"4. 平順內插往右移動不倒退且單幀不超距（移動幀數 %d）" % moved_frames
	)


## 5. smooth = false、loss = 0：client_pos() 等於最新收到那張
func _test_unsmooth_latest() -> void:
	var sim: PacketSim = PacketSim.new(505)
	sim.latency = 0.05
	sim.loss = 0.0
	sim.send_rate = 20.0
	sim.jitter = 0.0
	sim.smooth = false
	sim.host_pos = Vector2(10.0, 20.0)
	sim.reset()

	# 讓它送出一張並抵達
	sim.step(0.06) # sent_at ~ 0.05, pos = (10, 20)
	sim.host_pos = Vector2(80.0, 20.0)
	sim.step(0.05) # 第一張抵達 (0.05 + 0.05 = 0.10 <= 0.11)，同時送出第二張 (pos = 80, 20)
	var first_pos: Vector2 = sim.client_pos()
	sim.step(0.06) # 第二張抵達
	var second_pos: Vector2 = sim.client_pos()
	_check(
		first_pos.is_equal_approx(Vector2(10.0, 20.0)) and second_pos.is_equal_approx(Vector2(80.0, 20.0)),
		"5. 關閉平順時直接顯示最新收到的位置（%s -> %s）" % [str(first_pos), str(second_pos)]
	)


## 6. 晚到的舊紙條不會讓位置倒退（jitter = 0.2 時位置的 x 不倒退）
func _test_out_of_order_no_rewind() -> void:
	var sim: PacketSim = PacketSim.new(606)
	sim.latency = 0.05
	sim.loss = 0.0
	sim.send_rate = 30.0
	sim.jitter = 0.2
	sim.smooth = false
	sim.host_pos = Vector2(0.0, 50.0)
	sim.reset()

	var dt: float = 1.0 / 60.0
	var prev_x: float = sim.client_pos().x
	var rewound: bool = false
	for _i: int in range(240):
		sim.host_pos.x += 200.0 * dt
		sim.step(dt)
		var cur_x: float = sim.client_pos().x
		if cur_x < prev_x - 0.001:
			rewound = true
		prev_x = cur_x

	_check(
		not rewound and prev_x > 100.0,
		"6. 抖動 0.2 秒下晚到的舊紙條不倒退（最終 x = %.1f）" % prev_x
	)


## 7. 實例化 packet_lab.tscn，跑 120 幀，不報錯
func _test_scene_smoke() -> void:
	var lab: Control = LAB_SCENE.instantiate() as Control
	add_child(lab)
	for _i: int in range(120):
		await get_tree().process_frame
	var ok: bool = is_instance_valid(lab) and lab.is_inside_tree()
	lab.queue_free()
	await get_tree().process_frame
	_check(ok, "7. 實例化 packet_lab.tscn 跑 120 幀正常運作")


func _check(ok: bool, label: String) -> void:
	if ok:
		_passes += 1
		print("  PASS " + label)
	else:
		_fails.append(label)
		print("  FAIL " + label)


func _finish() -> void:
	print("[封包實驗室測試] %s" % ("全部 PASS（%d 項）" % _passes if _fails.is_empty() else "FAIL：" + "、".join(_fails)))
	get_tree().quit(0 if _fails.is_empty() else 1)
