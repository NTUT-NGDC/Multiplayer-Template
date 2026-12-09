extends Node
## 物理連結平台版測試（單一行程、不連線）：
##   godot --headless --fixed-fps 60 --path . res://addons/ngdc_net/tests/link_platform_test.tscn

const PLAYER_SPAWNER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/player_spawner.tscn")
const PLATFORM_PLAYER_SCENE: PackedScene = preload("res://addons/ngdc_net/player/platform_player.tscn")
const ROUND_SCENE: PackedScene = preload("res://addons/ngdc_net/round/net_round.tscn")
const CARRYABLE_SCENE: PackedScene = preload("res://addons/ngdc_net/link/carryable.tscn")
const DEMO_SCENE: PackedScene = preload("res://addons/ngdc_net/demo/link/link_platform_demo.tscn")

const FLOOR_Y: float = 600.0

var _fails: PackedStringArray = []
var _passes: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	await _test_1_side_view_gravity()
	await _test_2_top_down_no_gravity()
	await _test_3_platform_carry_and_throw()
	await _test_4_platform_static_drop()
	await _test_5_team_lift_not_enough_can_jump()
	await _test_6_team_lift_enough()
	await _test_7_team_lift_hold_drops()
	await _test_8_stand_on_box()
	await _test_9_demo_smoke()
	_finish()


## 1. 箱子（side_view）放在空中 100px，60 幀後落在地板上（y 跟地板頂端差 < 4px，速度幾乎 0）
func _test_1_side_view_gravity() -> void:
	var ctx: Dictionary = await _make_stage(0)
	var root: Node2D = ctx["root"] as Node2D

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.side_view = true
	box.position = Vector2(400.0, FLOOR_Y - 24.0 - 100.0)
	root.add_child(box)

	await _frames(60)
	var bottom_err: float = absf((box.global_position.y + 24.0) - FLOOR_Y)
	var speed: float = box.linear_velocity.length()
	_check(
		bottom_err < 4.0 and speed < 5.0,
		"1. 平台箱子有重力：60 幀後落在地板上（差 %.2f px，速度 %.2f）" % [bottom_err, speed]
	)
	await _cleanup(root)


## 2. 沒勾 side_view 的箱子放在空中，60 幀後還在原地（俯視角行為沒變）
func _test_2_top_down_no_gravity() -> void:
	var ctx: Dictionary = await _make_stage(0)
	var root: Node2D = ctx["root"] as Node2D

	var start_pos: Vector2 = Vector2(400.0, FLOOR_Y - 24.0 - 100.0)
	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.side_view = false
	box.position = start_pos
	root.add_child(box)

	await _frames(60)
	var drift: float = box.global_position.distance_to(start_pos)
	_check(
		drift < 1.0,
		"2. 沒勾 side_view 的箱子不會往下掉（位移 %.2f px）" % drift
	)
	await _cleanup(root)


## 3. 搬運：按 E 拿起來 → 往右走 60 幀 → Look 和本體在頭上附近；往右走時放下 → 箱子 x 速度 > 0、y 速度 < 0（往前上方）；120 幀後落地、x 速度幾乎 0（會停）
func _test_3_platform_carry_and_throw() -> void:
	var ctx: Dictionary = await _make_stage(1)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.side_view = true
	box.players_needed = 1
	box.throw_speed = 300.0
	box.position = Vector2(400.0, FLOOR_Y - 24.0)
	root.add_child(box)

	await _frames(5)
	d1.teleport(Vector2(355.0, FLOOR_Y - 18.0))
	await _frames(5)
	await _tap_e(d1)

	d1.input.move = Vector2.RIGHT
	await _frames(60)
	var expected_pos: Vector2 = d1.global_position + box.carry_offset
	var look: Node2D = box.get_node("Look") as Node2D
	var body_err: float = box.global_position.distance_to(expected_pos)
	var look_err: float = look.global_position.distance_to(expected_pos)
	_check(
		box.is_carried() and body_err < 12.0 and look_err < 12.0,
		"3a. 平台搬著走 60 幀後箱子本體和 Look 都在頭上附近（本體差 %.1f，Look 差 %.1f）" % [body_err, look_err]
	)

	await _tap_e(d1)
	var throw_vel: Vector2 = box.linear_velocity
	d1.input.move = Vector2.ZERO
	_check(
		box.holders.is_empty() and throw_vel.x > 50.0 and throw_vel.y < -50.0,
		"3b. 往右走時放下，箱子往前上方拋物線丟出（vx=%.1f，vy=%.1f）" % [throw_vel.x, throw_vel.y]
	)

	await _frames(120)
	var bottom_err: float = absf((box.global_position.y + 24.0) - FLOOR_Y)
	_check(
		bottom_err < 4.0 and absf(box.linear_velocity.x) < 5.0,
		"3c. 丟出 120 幀後落地且停止滑動（底差 %.2f px，vx=%.2f）" % [bottom_err, box.linear_velocity.x]
	)
	await _cleanup(root)


## 4. 沒在走時放下：箱子在假人旁邊、同一個高度附近（y 差 < 箱子高一半＋玩家半徑），沒被丟出去
func _test_4_platform_static_drop() -> void:
	var ctx: Dictionary = await _make_stage(1)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.side_view = true
	box.players_needed = 1
	box.throw_speed = 300.0
	box.position = Vector2(400.0, FLOOR_Y - 24.0)
	root.add_child(box)

	await _frames(5)
	d1.teleport(Vector2(355.0, FLOOR_Y - 18.0))
	await _frames(5)
	await _tap_e(d1)
	d1.input.move = Vector2.ZERO
	await _frames(15)
	await _tap_e(d1)

	var dx: float = absf(box.global_position.x - d1.global_position.x)
	var dy: float = absf(box.global_position.y - d1.global_position.y)
	var drop_speed: float = box.linear_velocity.length()
	_check(
		dx >= 10.0 and dx <= 100.0 and dy < box.size.y * 0.5 + d1.radius and drop_speed < 5.0,
		"4. 沒在走時原地放下：在假人旁邊同高度且未丟出（dx=%.1f，dy=%.1f，速=%.2f）" % [dx, dy, drop_speed]
	)
	await _cleanup(root)


## 5. 一起抬人數不夠：一個假人抓住往右走 60 幀 → 箱子幾乎沒動（< 8px）、假人 x 離 grip 不超過 40px；這時讓它跳一次，它離開地面超過 40px（沒被往下拉住）
func _test_5_team_lift_not_enough_can_jump() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var sofa: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	sofa.side_view = true
	sofa.players_needed = 2
	sofa.size = Vector2(140.0, 70.0)
	sofa.position = Vector2(500.0, FLOOR_Y - 35.0)
	root.add_child(sofa)

	await _frames(10)
	d1.teleport(Vector2(590.0, FLOOR_Y - 18.0))
	await _frames(5)
	await _tap_e(d1)

	var sofa_start: Vector2 = sofa.global_position
	var grip1: Vector2 = sofa.grips[0] if not sofa.grips.is_empty() else Vector2.ZERO
	d1.input.move = Vector2.RIGHT
	await _frames(60)
	var sofa_moved: float = sofa.global_position.distance_to(sofa_start)
	var grip_dx: float = absf(d1.global_position.x - (sofa.global_position.x + grip1.x))
	d1.input.move = Vector2.ZERO
	_check(
		sofa.holders.size() == 1 and sofa_moved < 8.0 and grip_dx <= 40.0,
		"5a. 平台一起抬人數不夠：箱子幾乎沒動（%.1f px < 8）且假人被拴在 grip 旁（%.1f px <= 40）" % [sofa_moved, grip_dx]
	)

	await _frames(5)
	var ground_y: float = d1.global_position.y
	_jump(d1)
	var min_y: float = ground_y
	for _i: int in range(35):
		await get_tree().physics_frame
		min_y = minf(min_y, d1.global_position.y)
	var jump_rise: float = ground_y - min_y
	_check(
		jump_rise > 40.0,
		"5b. 抓著時沒有被往下拉，可以跳起來（跳高 %.1f px > 40）" % jump_rise
	)
	await _cleanup(root)


## 6. 一起抬人數夠：兩個都抓住 → 箱子本體在兩人平均位置＋carry_offset 附近；兩人一起往右 60 幀 → 箱子往右超過 60px；其中一個跳一次，箱子 y 變化不超過跳的高度一半
func _test_6_team_lift_enough() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var sofa: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	sofa.side_view = true
	sofa.players_needed = 2
	sofa.size = Vector2(140.0, 70.0)
	sofa.position = Vector2(500.0, FLOOR_Y - 35.0)
	root.add_child(sofa)

	await _frames(10)
	d1.teleport(Vector2(410.0, FLOOR_Y - 18.0))
	d2.teleport(Vector2(590.0, FLOOR_Y - 18.0))
	await _frames(5)
	await _tap_e(d1)
	await _tap_e(d2)

	var expected_pos: Vector2 = (d1.global_position + d2.global_position) * 0.5 + sofa.carry_offset
	var body_err: float = sofa.global_position.distance_to(expected_pos)
	_check(
		sofa.is_lifted() and body_err < 12.0,
		"6a. 兩人抓住後沙發舉在兩人平均位置＋carry_offset 附近（差 %.1f px）" % body_err
	)

	var start_x: float = sofa.global_position.x
	d1.input.move = Vector2.RIGHT
	d2.input.move = Vector2.RIGHT
	await _frames(60)
	d1.input.move = Vector2.ZERO
	d2.input.move = Vector2.ZERO
	var moved_x: float = sofa.global_position.x - start_x
	_check(
		moved_x > 60.0,
		"6b. 兩人一起往右 60 幀，沙發往右超過 60px（%.1f px）" % moved_x
	)

	await _frames(10)
	var d1_ground_y: float = d1.global_position.y
	var sofa_base_y: float = sofa.global_position.y
	_jump(d1)
	var d1_min_y: float = d1_ground_y
	var sofa_min_y: float = sofa_base_y
	for _i: int in range(35):
		await get_tree().physics_frame
		d1_min_y = minf(d1_min_y, d1.global_position.y)
		sofa_min_y = minf(sofa_min_y, sofa.global_position.y)
	var d1_rise: float = d1_ground_y - d1_min_y
	var sofa_rise: float = sofa_base_y - sofa_min_y
	_check(
		d1_rise > 60.0 and sofa_rise <= d1_rise * 0.5 + 2.0,
		"6c. 其中一人跳一次，沙發只跟到一半不整台飛起（人 %.1f px，沙發 %.1f px）" % [d1_rise, sofa_rise]
	)
	await _cleanup(root)


## 7. 一起抬中一個人 hold() → holders 少一個、箱子解凍、60 幀後落在地板上
func _test_7_team_lift_hold_drops() -> void:
	var ctx: Dictionary = await _make_stage(2)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer
	var d2: NetPlayer = ctx["d2"] as NetPlayer

	var sofa: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	sofa.side_view = true
	sofa.players_needed = 2
	sofa.size = Vector2(140.0, 70.0)
	sofa.position = Vector2(500.0, FLOOR_Y - 35.0)
	root.add_child(sofa)

	await _frames(10)
	d1.teleport(Vector2(410.0, FLOOR_Y - 18.0))
	d2.teleport(Vector2(590.0, FLOOR_Y - 18.0))
	await _frames(5)
	await _tap_e(d1)
	await _tap_e(d2)

	d1.hold()
	await _frames(3)
	var holders_after: int = sofa.holders.size()
	var unfrozen: bool = not sofa.freeze
	await _frames(60)
	var bottom_err: float = absf((sofa.global_position.y + 35.0) - FLOOR_Y)
	_check(
		holders_after == 1 and unfrozen and bottom_err < 4.0,
		"7. 一起抬中一人 hold()：holders=%d、解凍=%s、60 幀後落回地板（差 %.2f px）" % [holders_after, str(unfrozen), bottom_err]
	)
	await _cleanup(root)


func _jump(player: NetPlayer) -> void:
	player.input.jump_count += 1


func _tap_e(player: NetPlayer) -> void:
	player.input.interact_held = true
	await _frames(1)
	player.input.interact_held = false
	await _frames(1)


## 8. 假人站在箱子上：PlatformMover.on_floor 是 true、standing_on 是那個箱子
func _test_8_stand_on_box() -> void:
	var ctx: Dictionary = await _make_stage(1)
	var root: Node2D = ctx["root"] as Node2D
	var d1: NetPlayer = ctx["d1"] as NetPlayer

	var box: Carryable = CARRYABLE_SCENE.instantiate() as Carryable
	box.side_view = true
	box.position = Vector2(400.0, FLOOR_Y - 24.0)
	root.add_child(box)

	await _frames(10)
	d1.teleport(Vector2(400.0, FLOOR_Y - 48.0 - 18.0 - 10.0))
	await _frames(40)
	var mover: PlatformMover = d1.get_node("Mover") as PlatformMover
	_check(
		mover.on_floor and mover.standing_on == box,
		"8. 假人站在箱子上：on_floor=%s，standing_on=%s" % [str(mover.on_floor), str(mover.standing_on)]
	)
	await _cleanup(root)


## 9. 實例化 link_platform_demo.tscn 跑 180 幀不報錯
func _test_9_demo_smoke() -> void:
	var demo: Node = DEMO_SCENE.instantiate()
	add_child(demo)
	await _frames(180)
	var sofa: Carryable = demo.get_node_or_null("Sofa") as Carryable
	var small_box: Carryable = demo.get_node_or_null("SmallBox") as Carryable
	_check(
		sofa != null and small_box != null and sofa.side_view and small_box.side_view and is_instance_valid(demo),
		"9. 示範關卡 link_platform_demo.tscn 跑 180 幀正常運作不報錯"
	)
	await _cleanup(demo)


func _make_stage(dummies: int) -> Dictionary:
	var root: Node2D = Node2D.new()

	var floor_body: StaticBody2D = StaticBody2D.new()
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	floor_body.position = Vector2(640.0, FLOOR_Y + 20.0)
	var floor_shape: CollisionShape2D = CollisionShape2D.new()
	var floor_rect: RectangleShape2D = RectangleShape2D.new()
	floor_rect.size = Vector2(1600.0, 40.0)
	floor_shape.shape = floor_rect
	floor_body.add_child(floor_shape)
	root.add_child(floor_body)

	var net_round: NetRound = ROUND_SCENE.instantiate() as NetRound
	net_round.countdown = 0.0
	net_round.duration = 0.0
	net_round.show_timer = false
	root.add_child(net_round)

	var spawner: PlayerSpawner = PLAYER_SPAWNER_SCENE.instantiate() as PlayerSpawner
	spawner.position = Vector2(100.0, FLOOR_Y - 40.0)
	spawner.player_scene = PLATFORM_PLAYER_SCENE
	spawner.test_dummies = dummies
	root.add_child(spawner)

	add_child(root)
	await _frames(4)
	var me: NetPlayer = spawner.get_player(1)
	if me != null:
		me.teleport(Vector2(80.0, FLOOR_Y - 20.0))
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
		print("[物理連結平台測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[物理連結平台測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
