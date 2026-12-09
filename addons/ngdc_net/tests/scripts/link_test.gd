extends Node
## 物理連結測試（單一行程、不連線）：
##   godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/link_test.tscn

const PLAYER_SPAWNER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/player_spawner.tscn")
const TOP_DOWN_PLAYER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/top_down_player.tscn")
const ROUND_SCENE: PackedScene = preload("res://addons/ngdc_net/round/net_round.tscn")
const ROPE_SCENE: PackedScene = preload("res://addons/ngdc_net/link/net_rope.tscn")
const CARRYABLE_SCENE: PackedScene = preload("res://addons/ngdc_net/link/carryable.tscn")
const DEMO_SCENE: PackedScene = preload("res://addons/ngdc_net/demo/link/link_demo.tscn")

var _fails: PackedStringArray = []
var _passes: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	await _test_1_rope_player_to_player()
	await _test_2_rope_pin_to_rigidbody()
	await _test_3_rope_missing_endpoint()
	await _test_4_carry_single()
	await _test_5_drop_and_throw()
	await _test_6_team_lift()
	await _test_7_hold_releases_and_stops()
	await _test_8_demo_smoke()
	_finish()


## 1. 繩子（玩家—玩家，length 128）：兩個假人放在 300px 外，60 幀後距離變小；距離小於 length 時，繩子不改任何人的速度
func _test_1_rope_player_to_player() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var rope: NetRope = ROPE_SCENE.instantiate() as NetRope
	rope.a_player = 2
	rope.b_player = 3
	rope.length = 128.0
	root.add_child(rope)

	d1.teleport(Vector2(300.0, 360.0))
	d2.teleport(Vector2(600.0, 360.0))
	await _frames(60)
	var dist_after: float = d1.global_position.distance_to(d2.global_position)
	_check(dist_after < 200.0, "1a. 玩家—玩家繩子超過長度會往中間拉（300px → %.1f px）" % dist_after)

	# 距離小於 length 時，繩子不改任何人的速度
	d1.teleport(Vector2(400.0, 360.0))
	d2.teleport(Vector2(480.0, 360.0))
	await _frames(2)
	d2.input.move = Vector2.RIGHT
	await _frames(5)
	var d1_vel_while_slack: Vector2 = d1.linear_velocity
	var d2_vel_while_slack: Vector2 = d2.linear_velocity
	d2.input.move = Vector2.ZERO
	_check(
		d1_vel_while_slack.length() < 0.01 and d2_vel_while_slack.x > 0.0 and d1.global_position.distance_to(d2.global_position) < rope.length,
		"1b. 距離小於 length 時不改任何人的速度（d1 速 %.2f，d2.x %.1f）" % [d1_vel_while_slack.length(), d2_vel_while_slack.x]
	)
	await _cleanup(root)


## 2. 繩子（釘子—RigidBody2D）：把箱子往外丟（設 linear_velocity），60 幀後離釘子不超過 length＋20
func _test_2_rope_pin_to_rigidbody() -> void:
	var ctx: Dictionary = await _make_stage(0)
	var root: Node2D = ctx["root"] as Node2D

	var box: RigidBody2D = RigidBody2D.new()
	box.name = "Box"
	box.gravity_scale = 0.0
	box.position = Vector2(400.0, 360.0)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(40.0, 40.0)
	shape.shape = rect
	box.add_child(shape)
	root.add_child(box)

	var rope: NetRope = ROPE_SCENE.instantiate() as NetRope
	rope.position = Vector2(400.0, 360.0)
	rope.length = 120.0
	rope.b_path = NodePath("../Box")
	root.add_child(rope)

	await _frames(2)
	box.linear_velocity = Vector2(600.0, 0.0)
	await _frames(60)
	var dist: float = box.global_position.distance_to(rope.global_position)
	_check(
		dist <= rope.length + 20.0,
		"2. 釘子—RigidBody2D 往外丟後被繩子拉住（距離 %.1f px <= %.0f）" % [dist, rope.length + 20.0]
	)
	await _cleanup(root)


## 3. 繩子找不到那端（b_player 5、只有 3 個人）：不報錯、不拉
func _test_3_rope_missing_endpoint() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var rope: NetRope = ROPE_SCENE.instantiate() as NetRope
	rope.a_player = 2
	rope.b_player = 5
	rope.length = 64.0
	root.add_child(rope)

	d1.teleport(Vector2(300.0, 360.0))
	d2.teleport(Vector2(700.0, 360.0))
	await _frames(30)
	_check(
		d1.global_position.distance_to(Vector2(300.0, 360.0)) < 1.0 and d1.linear_velocity.length() < 0.01,
		"3. 找不到另一端時不報錯、不拉（位移 %.2f px，速度 %.2f）" % [d1.global_position.distance_to(Vector2(300.0, 360.0)), d1.linear_velocity.length()]
	)
	await _cleanup(root)


## 4. 搬運：假人靠近小箱子，按一下 E → holders 是它；往右走 60 幀 → 箱子本體和 Look 都在它頭上附近；速度不超過最快速度 × slow＋5
func _test_4_carry_single() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.position = Vector2(400.0, 360.0)
	box.players_needed = 1
	box.slow = 0.7
	var picked_events: Array[Array] = []
	box.picked_up.connect(func(by: Array) -> void: picked_events.append(by))
	root.add_child(box)

	d1.teleport(Vector2(355.0, 360.0))
	await _frames(3)
	await _tap_e(d1)
	_check(
		box.holders.size() == 1 and box.holders[0] == d1.peer_id and picked_events.size() == 1,
		"4a. 按 E 搬起箱子（holders=%s，picked_up 次數=%d）" % [str(box.holders), picked_events.size()]
	)

	var mover: TopDownMover = d1.get_node("Mover") as TopDownMover
	var max_allowed: float = mover.speed * box.slow + 5.0
	var max_seen_speed: float = 0.0
	d1.input.move = Vector2.RIGHT
	for _i: int in range(60):
		await get_tree().physics_frame
		max_seen_speed = maxf(max_seen_speed, d1.linear_velocity.length())
	d1.input.move = Vector2.ZERO

	var expected_pos: Vector2 = d1.global_position + box.carry_offset
	var look: Node2D = box.get_node("Look") as Node2D
	var body_err: float = box.global_position.distance_to(expected_pos)
	var look_err: float = look.global_position.distance_to(expected_pos)
	_check(
		body_err < 12.0 and look_err < 12.0,
		"4b. 搬著走 60 幀後箱子本體和 Look 都在頭上附近（本體差 %.1f px，Look 差 %.1f px）" % [body_err, look_err]
	)
	_check(
		max_seen_speed <= max_allowed,
		"4c. 搬運時速度不超過最快速度×slow+5（實測 %.1f <= %.1f）" % [max_seen_speed, max_allowed]
	)
	await _cleanup(root)


## 5. 放下：再按一下 E → holders 空、碰撞層恢復、箱子在假人附近；往右走時放下，箱子有往右的速度
func _test_5_drop_and_throw() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.position = Vector2(400.0, 360.0)
	box.players_needed = 1
	box.throw_speed = 300.0
	var drop_count: Array[int] = [0]
	box.dropped.connect(func() -> void: drop_count[0] += 1)
	root.add_child(box)

	var base_layer: int = box.collision_layer
	var base_mask: int = box.collision_mask
	d1.teleport(Vector2(355.0, 360.0))
	await _frames(3)
	await _tap_e(d1)
	await _frames(2)

	# 靜止放下
	await _tap_e(d1)
	var dist_static: float = box.global_position.distance_to(d1.global_position)
	_check(
		box.holders.is_empty() and box.collision_layer == base_layer and box.collision_mask == base_mask and dist_static < 100.0 and drop_count[0] == 1,
		"5a. 再按 E 放下：holders 空、碰撞層恢復、在假人附近（距離 %.1f px，layer=%d，dropped=%d）" % [dist_static, box.collision_layer, drop_count[0]]
	)

	# 再次拿起並往右走時放下 → 有往右的速度
	await _frames(3)
	await _tap_e(d1)
	d1.input.move = Vector2.RIGHT
	await _frames(20)
	await _tap_e(d1)
	var throw_vx: float = box.linear_velocity.x
	d1.input.move = Vector2.ZERO
	_check(
		box.holders.is_empty() and throw_vx > 100.0,
		"5b. 往右走時放下，箱子有往右的速度（vx=%.1f px/s）" % throw_vx
	)
	await _cleanup(root)


## 6. 一起抬（needed 2）：一個假人抓住往右走 60 幀 → 箱子幾乎沒動（< 8px）、假人離 grip 不超過 40px；第二個也抓住，兩個一起往右 60 幀 → 箱子往右超過 60px
func _test_6_team_lift() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var sofa: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	sofa.position = Vector2(400.0, 360.0)
	sofa.size = Vector2(140.0, 70.0)
	sofa.players_needed = 2
	sofa.label = "沙發"
	var picked_events: Array[Array] = []
	sofa.picked_up.connect(func(by: Array) -> void: picked_events.append(by))
	root.add_child(sofa)

	# 假人 1 站在沙發上方抓住並往右走 60 幀（人數不夠）
	d1.teleport(Vector2(400.0, 300.0))
	d2.teleport(Vector2(400.0, 420.0))
	await _frames(3)
	await _tap_e(d1)
	var sofa_start: Vector2 = sofa.global_position
	var grip1: Vector2 = sofa.grips[0] if not sofa.grips.is_empty() else Vector2.ZERO
	d1.input.move = Vector2.RIGHT
	await _frames(60)
	var sofa_moved_alone: float = sofa.global_position.distance_to(sofa_start)
	var d1_grip_dist: float = d1.global_position.distance_to(sofa.global_position + grip1)
	d1.input.move = Vector2.ZERO
	_check(
		sofa.holders.size() == 1 and picked_events.is_empty() and sofa_moved_alone < 8.0 and d1_grip_dist <= 40.0,
		"6a. 一起抬人數不夠：箱子幾乎沒動（%.1f px < 8）且假人被拴在 grip 旁（%.1f px <= 40）" % [sofa_moved_alone, d1_grip_dist]
	)

	# 假人 2 也抓住，兩人一起往右走 60 幀
	await _frames(5)
	await _tap_e(d2)
	var sofa_before_lift: Vector2 = sofa.global_position
	d1.input.move = Vector2.RIGHT
	d2.input.move = Vector2.RIGHT
	await _frames(60)
	d1.input.move = Vector2.ZERO
	d2.input.move = Vector2.ZERO
	var moved_x: float = sofa.global_position.x - sofa_before_lift.x
	_check(
		sofa.holders.size() == 2 and picked_events.size() == 1 and moved_x > 60.0,
		"6b. 一起抬人數夠了：兩人往右走 60 幀，箱子往右超過 60px（%.1f px，picked_up=%d）" % [moved_x, picked_events.size()]
	)
	await _cleanup(root)


## 7. 抓著的人 hold()（死掉）→ 從 holders 拿掉；一起抬人數不夠了 → 箱子停下來
func _test_7_hold_releases_and_stops() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var sofa: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	sofa.position = Vector2(400.0, 360.0)
	sofa.size = Vector2(140.0, 70.0)
	sofa.players_needed = 2
	var drop_count: Array[int] = [0]
	sofa.dropped.connect(func() -> void: drop_count[0] += 1)
	root.add_child(sofa)

	d1.teleport(Vector2(400.0, 300.0))
	d2.teleport(Vector2(400.0, 420.0))
	await _frames(3)
	await _tap_e(d1)
	await _tap_e(d2)

	d1.input.move = Vector2.RIGHT
	d2.input.move = Vector2.RIGHT
	await _frames(20)
	var speed_while_lifting: float = sofa.linear_velocity.length()

	# 假人 1 死掉（hold）
	d1.hold()
	await _frames(10)
	var pos_after_drop: Vector2 = sofa.global_position
	await _frames(20)
	var drift_after_stop: float = sofa.global_position.distance_to(pos_after_drop)
	d1.input.move = Vector2.ZERO
	d2.input.move = Vector2.ZERO

	_check(
		speed_while_lifting > 50.0
		and not sofa.has_holder(d1.peer_id)
		and sofa.holders.size() == 1
		and drop_count[0] == 1
		and sofa.linear_velocity.length() < 5.0
		and drift_after_stop < 2.0,
		"7. 抓著的人 hold() 會移出 holders，人數不夠箱子停下來（抬時 %.1f，停後 %.2f，漂移 %.2f px）" % [speed_while_lifting, sofa.linear_velocity.length(), drift_after_stop]
	)
	await _cleanup(root)


## 8. 實例化 link_demo.tscn 跑 180 幀不報錯
func _test_8_demo_smoke() -> void:
	var demo: Node = DEMO_SCENE.instantiate()
	add_child(demo)
	await _frames(180)
	var sofa: Carryable = demo.get_node_or_null("Sofa") as Carryable
	var rope: NetRope = demo.get_node_or_null("PinRope") as NetRope
	_check(
		sofa != null and rope != null and is_instance_valid(demo),
		"8. 示範關卡 link_demo.tscn 跑 180 幀正常運作不報錯"
	)
	await _cleanup(demo)


func _tap_e(player: NetPlayer) -> void:
	player.input.interact_held = true
	await _frames(1)
	player.input.interact_held = false
	await _frames(1)


func _make_stage(dummies: int) -> Dictionary:
	var root: Node2D = Node2D.new()
	var net_round: NetRound = ROUND_SCENE.instantiate() as NetRound
	net_round.countdown = 0.0
	net_round.duration = 0.0
	net_round.show_timer = false
	root.add_child(net_round)

	var spawner: PlayerSpawner = PLAYER_SPAWNER_SCENE.instantiate() as PlayerSpawner
	spawner.position = Vector2(200.0, 200.0)
	spawner.player_scene = TOP_DOWN_PLAYER_SCENE
	spawner.test_dummies = dummies
	root.add_child(spawner)

	add_child(root)
	await _frames(4)
	var me: NetPlayer = spawner.get_player(1)
	if me != null:
		me.teleport(Vector2(100.0, 100.0))
	var d1: NetPlayer = spawner.get_player(Net.DUMMY_ID) if dummies >= 1 else null
	var d2: NetPlayer = spawner.get_player(Net.DUMMY_ID + 1) if dummies >= 2 else null
	return {"root": root, "spawner": spawner, "me": me, "d1": d1, "d2": d2}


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
		print("[物理連結測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[物理連結測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
