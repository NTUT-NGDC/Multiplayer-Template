extends Node
## 波次表測試（單一行程、不連線）：
##   godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/wave_test.tscn

const UNIT_SCENE: PackedScene = preload("res://addons/ngdc_net/zone/zone.tscn")
const PLAYER_SPAWNER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/player_spawner.tscn")
const TOP_DOWN_PLAYER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/top_down_player.tscn")
const ROUND_SCENE: PackedScene = preload("res://addons/ngdc_net/round/net_round.tscn")
const DEMO_SCENE: PackedScene = preload("res://addons/ngdc_net/demo/wave/wave_demo.tscn")

var _fails: PackedStringArray = []
var _passes: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	await _test_1_interval_and_order()
	await _test_2_extra_per_player()
	await _test_3_two_waves_and_signal()
	await _test_4_max_alive()
	await _test_5_repeat_last()
	await _test_6_all_cleared_once()
	await _test_7_round_countdown()
	await _test_8_demo_smoke()
	_finish()


## 1. 一波 3 隻、間隔 0.2 秒：時間到之前 0 隻；1 秒後剛好 3 隻；位置照 Marker2D 輪流
func _test_1_interval_and_order() -> void:
	var root: Node2D = Node2D.new()
	var spawner: WaveSpawner = _make_spawner([_make_wave(0.5, 3, 0.0, 0.2)])
	var m1: Marker2D = Marker2D.new()
	m1.position = Vector2(100.0, 200.0)
	var m2: Marker2D = Marker2D.new()
	m2.position = Vector2(300.0, 400.0)
	spawner.add_child(m1)
	spawner.add_child(m2)
	spawner.position = Vector2(640.0, 360.0)                     # 不放在原點：生成的位置不能多加上生成器自己的位置
	root.add_child(spawner)
	add_child(root)

	await _frames(24) # 0.4 秒
	var before_count: int = spawner.alive_count()
	await _frames(36) # 共 1.0 秒
	var after_count: int = spawner.alive_count()
	var positions: Array[Vector2] = []
	for u: Node2D in _spawned_units(spawner):
		positions.append(u.global_position)
	_check(
		before_count == 0 and after_count == 3,
		"1a. 時間到前 0 隻（%d）、1 秒後剛好 3 隻（%d）" % [before_count, after_count]
	)
	_check(
		positions.size() == 3
		and positions[0].is_equal_approx(m1.global_position)
		and positions[1].is_equal_approx(m2.global_position)
		and positions[2].is_equal_approx(m1.global_position),
		"1b. 生成器不在原點時，位置照 Marker2D 輪流（%s）" % str(positions)
	)
	await _cleanup(root)


## 2. extra_per_player：PlayerSpawner test_dummies = 1（共 2 人）、count 2 + extra 1.0 -> 3 隻
func _test_2_extra_per_player() -> void:
	var root: Node2D = Node2D.new()
	var player_spawner: PlayerSpawner = PLAYER_SPAWNER_SCENE.instantiate() as PlayerSpawner
	player_spawner.player_scene = TOP_DOWN_PLAYER_SCENE
	player_spawner.test_dummies = 1
	root.add_child(player_spawner)

	var spawner: WaveSpawner = _make_spawner([_make_wave(0.2, 2, 1.0, 0.0)])
	root.add_child(spawner)
	add_child(root)

	await _frames(20)
	_check(
		spawner.alive_count() == 3,
		"2. 2 人時 count 2 + extra 1.0 生出 3 隻（%d）" % spawner.alive_count()
	)
	await _cleanup(root)


## 3. 兩波：第 2 波 delay 1.0，第 1 波開始後 0.9 秒還沒生第 2 波、1.2 秒後生了；wave_started 收到 1、2
func _test_3_two_waves_and_signal() -> void:
	var root: Node2D = Node2D.new()
	var spawner: WaveSpawner = _make_spawner([
		_make_wave(0.2, 1, 0.0, 0.0),
		_make_wave(1.0, 2, 0.0, 0.0),
	])
	var started_numbers: Array[int] = []
	spawner.wave_started.connect(func(n: int) -> void: started_numbers.append(n))
	root.add_child(spawner)
	add_child(root)

	await _frames(12) # 0.2 秒，第 1 波開始
	await _frames(54) # 第 1 波開始後 0.9 秒
	var at_09_count: int = spawner.alive_count()
	var at_09_waves: Array[int] = started_numbers.duplicate()
	await _frames(18) # 第 1 波開始後 1.2 秒
	var at_12_count: int = spawner.alive_count()
	_check(
		at_09_count == 1 and at_09_waves == [1] and at_12_count == 3 and started_numbers == [1, 2],
		"3. 兩波計時與 wave_started 順序正確（0.9s: %d隻 %s, 1.2s: %d隻 %s）" % [at_09_count, str(at_09_waves), at_12_count, str(started_numbers)]
	)
	await _cleanup(root)


## 4. max_alive 2、count 5：任何時候都不超過 2 隻；刪掉 1 隻之後會補
func _test_4_max_alive() -> void:
	var root: Node2D = Node2D.new()
	var spawner: WaveSpawner = _make_spawner([_make_wave(0.05, 5, 0.0, 0.05)])
	spawner.max_alive = 2
	root.add_child(spawner)
	add_child(root)

	var max_seen: int = 0
	for _i: int in range(30):
		await get_tree().physics_frame
		max_seen = maxi(max_seen, spawner.alive_count())

	var before_delete: int = spawner.alive_count()
	var units: Array[Node2D] = _spawned_units(spawner)
	if not units.is_empty():
		units[0].queue_free()
	await _frames(15)
	var after_refill: int = spawner.alive_count()
	_check(
		max_seen <= 2 and before_delete == 2 and after_refill == 2,
		"4. max_alive 2 上限不超過且刪掉後會補（最大 %d、刪前 %d、補後 %d）" % [max_seen, before_delete, after_refill]
	)
	await _cleanup(root)


## 5. after_last 重複最後一波：最後一波之後還會再生（wave_number 繼續加）
func _test_5_repeat_last() -> void:
	var root: Node2D = Node2D.new()
	var spawner: WaveSpawner = _make_spawner([_make_wave(0.2, 1, 0.0, 0.0)])
	spawner.after_last = WaveSpawner.AfterLast.REPEAT_LAST
	root.add_child(spawner)
	add_child(root)

	await _frames(45) # 0.75 秒：0.2s 第 1 波、0.4s 第 2 波、0.6s 第 3 波
	_check(
		spawner.wave_number >= 3 and spawner.alive_count() >= 3,
		"5. 重複最後一波會繼續生且 wave_number 遞增（波數 %d、隻數 %d）" % [spawner.wave_number, spawner.alive_count()]
	)
	await _cleanup(root)


## 6. after_last 停止：全部生完、全部刪掉後 all_cleared 剛好發一次
func _test_6_all_cleared_once() -> void:
	var root: Node2D = Node2D.new()
	var spawner: WaveSpawner = _make_spawner([_make_wave(0.1, 2, 0.0, 0.05)])
	spawner.after_last = WaveSpawner.AfterLast.STOP
	var cleared_count: Array[int] = [0]
	spawner.all_cleared.connect(func() -> void: cleared_count[0] += 1)
	root.add_child(spawner)
	add_child(root)

	await _frames(15) # 生完 2 隻
	var cleared_before: int = cleared_count[0]
	var units: Array[Node2D] = _spawned_units(spawner)
	if units.size() >= 1:
		units[0].queue_free()
	await _frames(3)
	var cleared_half: int = cleared_count[0]
	if units.size() >= 2:
		units[1].queue_free()
	await _frames(30)
	_check(
		cleared_before == 0 and cleared_half == 0 and cleared_count[0] == 1,
		"6. 全部生完並清光後 all_cleared 剛好發一次（前 %d、半 %d、後 %d）" % [cleared_before, cleared_half, cleared_count[0]]
	)
	await _cleanup(root)


## 7. 有 NetRound 且在倒數中：不生；開始後才生
func _test_7_round_countdown() -> void:
	var root: Node2D = Node2D.new()
	var net_round: NetRound = ROUND_SCENE.instantiate() as NetRound
	net_round.countdown = 0.5
	net_round.duration = 30.0
	net_round.show_timer = false
	root.add_child(net_round)

	var spawner: WaveSpawner = _make_spawner([_make_wave(0.2, 2, 0.0, 0.0)])
	root.add_child(spawner)
	add_child(root)

	await _frames(24) # 0.4 秒仍在倒數
	var during_countdown: int = spawner.alive_count()
	await _frames(30) # 再 0.5 秒（總 0.9 秒，已過倒數 0.5 + delay 0.2）
	var after_start: int = spawner.alive_count()
	_check(
		during_countdown == 0 and after_start == 2,
		"7. NetRound 倒數中不生、開始後才生（倒數 %d、開始後 %d）" % [during_countdown, after_start]
	)
	await _cleanup(root)


## 8. 實例化 wave_demo.tscn 跑 180 幀不報錯，而且有生出史萊姆
func _test_8_demo_smoke() -> void:
	var demo: Node = DEMO_SCENE.instantiate()
	add_child(demo)
	await _frames(180)
	var spawner: WaveSpawner = demo.get_node("WaveSpawner") as WaveSpawner
	var alive_now: int = spawner.alive_count() if spawner != null else 0
	var wave_now: int = spawner.wave_number if spawner != null else 0
	_check(
		spawner != null and wave_now >= 1 and alive_now > 0,
		"8. 示範關卡跑 180 幀正常運作並生出史萊姆（第 %d 波、場上 %d 隻）" % [wave_now, alive_now]
	)
	await _cleanup(demo)


func _make_wave(delay: float, count: int, extra: float, interval: float) -> SpawnWave:
	var w: SpawnWave = SpawnWave.new()
	w.delay = delay
	w.scene = UNIT_SCENE
	w.count = count
	w.extra_per_player = extra
	w.interval = interval
	w.place = SpawnWave.Place.MARKERS_ORDER
	return w


func _make_spawner(wave_list: Array[SpawnWave]) -> WaveSpawner:
	var spawner: WaveSpawner = WaveSpawner.new()
	spawner.announce = false
	spawner.waves = wave_list
	return spawner


func _spawned_units(spawner: WaveSpawner) -> Array[Node2D]:
	var list: Array[Node2D] = []
	for child: Node in spawner.get_children():
		if child is Marker2D or child is MultiplayerSpawner or child is MultiplayerSynchronizer:
			continue
		if not child.is_queued_for_deletion() and child is Node2D:
			list.append(child as Node2D)
	return list


func _cleanup(node: Node) -> void:
	node.queue_free()
	await _frames(2)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


func _check(ok: bool, text: String) -> void:
	if ok:
		_passes += 1
		print("  PASS ", text)
	else:
		_fails.append(text)
		print("  FAIL ", text)


func _finish(error: String = "") -> void:
	if not error.is_empty():
		_fails.append(error)
	if _fails.is_empty():
		print("[波次表測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[波次表測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
