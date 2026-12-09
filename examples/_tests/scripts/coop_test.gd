extends Node
## 一起過關（合作平台）範例測試（不用連線，自己＋1 個假人）：
## 疊羅漢、壓力板開門、巡邏怪回頭、掉下去從隊友頭上復活、被怪碰到、重生旗、鏈子、全員到終點。
##   godot --headless --path . res://examples/_tests/coop_test.tscn

const LEVEL: String = "res://examples/coop/levels/coop.tscn"

var _fails: PackedStringArray = []
var _passes: int = 0
var _level: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	_level = (load(LEVEL) as PackedScene).instantiate()
	(_level.get_node("NetRound") as NetRound).countdown = 0.0
	(_level.get_node("PlayerSpawner") as PlayerSpawner).test_dummies = 1   # 範例關卡沒有假人（鏡頭會被它拖住），測試自己加
	add_child(_level)
	await _frames(40)
	var spawner: PlayerSpawner = _level.get_node("PlayerSpawner")
	var me: NetPlayer = spawner.get_player(1)
	var dummy: NetPlayer = spawner.get_player(Net.DUMMY_ID)
	_check(me != null and dummy != null, "生出自己和 1 個假人")
	if me == null or dummy == null:
		_finish()
		return
	_check(_mover(me).on_floor and _mover(dummy).on_floor, "兩個人都站在地上")

	# 疊羅漢：站在別人頭上不會滑下來
	me.teleport(Vector2(400, 560))
	dummy.teleport(Vector2(400, 624))
	await _frames(60)
	_check(absf(me.global_position.x - dummy.global_position.x) < 6.0 and me.global_position.y < dummy.global_position.y - 25.0, "疊羅漢：站在假人頭上不會滑下來（差 %.0f px）" % (me.global_position.x - dummy.global_position.x))
	_check(_mover(me).standing_on == dummy, "疊羅漢：腳下踩的是假人（可以從頭上起跳）")
	var bottom_y: float = dummy.global_position.y
	var bottom_top: float = bottom_y
	dummy.input.jump_count += 1
	for i: int in 30:
		await get_tree().physics_frame
		bottom_top = minf(bottom_top, dummy.global_position.y)
	_check(bottom_y - bottom_top < 4.0, "疊羅漢：下面的人被踩著跳不起來（離地 %.0f px）" % (bottom_y - bottom_top))
	var top_y: float = me.global_position.y
	var top_top: float = top_y
	Input.action_press(&"attack")
	await _frames(2)
	Input.action_release(&"attack")
	for i: int in 30:
		await get_tree().physics_frame
		top_top = minf(top_top, me.global_position.y)
	_check(top_y - top_top > 40.0, "疊羅漢：上面的人可以從頭上起跳（跳高 %.0f px）" % (top_y - top_top))
	await _frames(60)

	# 高牆上的壓力板：門打開就不會再關
	var gate1: CoopGate = _level.get_node("Gate1")
	_check(not gate1.opened, "第 1 道門一開始關著")
	me.teleport(Vector2(672, 478))
	await _frames(20)
	_check(gate1.opened, "站上高牆上的壓力板：第 1 道門打開")
	me.teleport(Vector2(400, 560))
	await _frames(20)
	_check(gate1.opened, "離開壓力板：第 1 道門還開著（開了就不關）")

	# 兩邊都有壓力板的門：任一塊有人就開，沒人就關
	var gate2: CoopGate = _level.get_node("Gate2")
	me.teleport((_level.get_node("Plate3") as Node2D).global_position + Vector2(0, -8))
	await _frames(20)
	_check(gate2.opened, "第 2 道門：門後面那塊壓力板有人就開")
	me.teleport(Vector2(1300, 610))
	await _frames(20)
	_check(not gate2.opened, "第 2 道門：沒人站就關起來")
	var plate2: CoopPlate = _level.get_node("Plate2")
	me.teleport(plate2.global_position + Vector2(-plate2.size.x / 2.0 - 15.0 + 4.0, -7.0))   # 站在板子旁邊，身體跟板子疊 4 px
	await _frames(20)
	_check(not gate2.opened and plate2.count == 0, "壓力板：站在旁邊擦到邊不算")
	me.teleport(plate2.global_position + Vector2(0, -20))                                    # 身體已經碰到感應範圍，但腳還在空中
	await _frames(2)
	var midair: bool = plate2.count == 0
	await _frames(40)
	_check(midair and gate2.opened and plate2.count == 1, "壓力板：在空中經過不算，腳踩上去才算")
	me.teleport(Vector2(1300, 610))
	await _frames(20)

	# 巡邏怪：走到平台邊緣回頭
	var enemy: PatrolEnemy = _level.get_node("Enemy1")
	var start_y: float = enemy.global_position.y
	var turns: int = 0
	var facing: int = enemy.facing
	var left: float = enemy.global_position.x
	var right: float = left
	for i: int in 540:
		await get_tree().physics_frame
		if enemy.facing != facing:
			turns += 1
			facing = enemy.facing
		left = minf(left, enemy.global_position.x)
		right = maxf(right, enemy.global_position.x)
	_check(turns >= 2, "巡邏怪：走到平台邊緣會回頭（9 秒回頭 %d 次）" % turns)
	_check(absf(enemy.global_position.y - start_y) < 2.0 and left >= 154 * 16 and right <= 176 * 16, "巡邏怪：沒有掉下去（%.0f～%.0f）" % [left, right])

	# 掉下去：過一下從隊友頭上掉下來
	var respawner: Respawner = _level.get_node("Respawner")
	dummy.teleport(Vector2(300, 624))
	me.teleport(Vector2(2600, 700))
	await _wait(func() -> bool: return respawner.is_waiting(me), 2.0)
	_check(respawner.is_waiting(me) and not me.visible, "掉到坑裡：死掉、看不見")
	await _wait(func() -> bool: return not respawner.is_waiting(me), 4.0)
	await _frames(2)
	_check(me.visible and absf(me.global_position.x - 300.0) < 4.0 and me.global_position.y < dummy.global_position.y - 40.0, "復活：出現在隊友頭上（%.0f, %.0f）" % [me.global_position.x, me.global_position.y])
	await _frames(60)
	_check(_mover(me).on_floor, "復活後掉下來站好")

	# 被巡邏怪碰到
	me.teleport(enemy.global_position)
	await _frames(5)
	_check(respawner.is_waiting(me), "被巡邏怪碰到：死掉")
	await _wait(func() -> bool: return not respawner.is_waiting(me), 4.0)

	# 重生旗：沒有人站在地上可以踩時回這裡
	var flag: Checkpoint = _level.get_node("Checkpoint1")
	me.teleport(flag.global_position)
	await _frames(5)
	_check(flag.active, "碰到重生旗：插起來")
	respawner.place = Respawner.Place.CHECKPOINT
	me.teleport(Vector2(2600, 700))
	await _wait(func() -> bool: return respawner.is_waiting(me), 2.0)
	await _wait(func() -> bool: return not respawner.is_waiting(me), 4.0)
	_check(me.global_position.distance_to(flag.spawn_position()) < 80.0, "選「重生點」：從重生旗復活")
	respawner.place = Respawner.Place.TEAMMATE

	# 鏈子：離太遠會被拉回來
	var chain: CoopChain = _level.get_node("Chain")
	chain.enabled = true
	me.teleport(Vector2(900, 610))
	dummy.teleport(Vector2(400, 610))
	await _frames(90)
	var distance: float = me.global_position.distance_to(dummy.global_position)
	_check(distance < chain.length + 40.0, "鏈子：離太遠會被拉回來（剩 %.0f px）" % distance)
	_check(me.has_meta(&"partner") and me.get_meta(&"partner") == dummy, "鏈子：綁在一起的人互相是 partner（復活先找他）")
	chain.enabled = false

	# 壓力板算箱子：箱子掉上去會開門、搬起來就不算、關掉 count_boxes 就不算
	me.teleport(Vector2(400, 610))
	dummy.teleport(Vector2(1415, 624))
	await _frames(10)
	var box_scene: PackedScene = load("res://examples/coop/features/box/box.tscn") as PackedScene
	var box: Carryable = box_scene.instantiate() as Carryable
	box.position = plate2.global_position + Vector2(0, -64)
	_level.add_child(box)
	await _frames(45)
	_check(plate2.count == 1 and gate2.opened, "壓力板算箱子：箱子掉到壓力板上，門打開")

	dummy.input.interact_held = true
	await _frames(1)
	dummy.input.interact_held = false
	await _frames(15)
	_check(box.is_carried() and plate2.count == 0 and not gate2.opened, "壓力板算箱子：搬起來後不算在壓力板上，門關起來")

	box.queue_free()
	await _frames(2)
	plate2.count_boxes = false
	var box2: Carryable = box_scene.instantiate() as Carryable
	box2.position = plate2.global_position + Vector2(0, -64)
	_level.add_child(box2)
	await _frames(45)
	_check(plate2.count == 0 and not gate2.opened, "壓力板算箱子：關掉 count_boxes 時，箱子壓上去不算")
	box2.queue_free()
	await _frames(2)
	plate2.count_boxes = true

	# 重量往下傳：站在壓著板子的箱子上、疊羅漢站在別人頭上，都算
	var old_needed: int = plate2.needed
	plate2.needed = 2
	var box3: Carryable = box_scene.instantiate() as Carryable
	box3.position = plate2.global_position + Vector2(0, -64)
	_level.add_child(box3)
	await _frames(45)
	me.teleport(box3.global_position + Vector2(0, -box3.size.y / 2.0 - me.radius - 2.0))
	await _frames(30)
	_check(_mover(me).standing_on == box3 and plate2.count == 2 and gate2.opened, "壓力板：箱子壓著、人站在箱子上，兩個都算（%d/2）" % plate2.count)
	box3.queue_free()
	me.teleport(Vector2(400, 610))
	await _frames(5)
	dummy.teleport(plate2.global_position + Vector2(0, -20))
	await _frames(20)
	me.teleport(dummy.global_position + Vector2(0, -dummy.radius - me.radius - 2.0))
	await _frames(30)
	_check(_mover(me).standing_on == dummy and plate2.count == 2 and gate2.opened, "壓力板：疊羅漢站在別人頭上也算（%d/2）" % plate2.count)

	# 疊在箱子上（人 → 人 → 箱子 → 板子）：每一幀都要是 3，門不能閃
	me.teleport(Vector2(400, 610))
	dummy.teleport(Vector2(400, 624))
	plate2.needed = 3
	var box4: Carryable = box_scene.instantiate() as Carryable
	box4.position = plate2.global_position + Vector2(0, -64)
	_level.add_child(box4)
	await _frames(45)
	dummy.teleport(box4.global_position + Vector2(0, -box4.size.y / 2.0 - dummy.radius - 2.0))
	await _frames(20)
	me.teleport(dummy.global_position + Vector2(0, -dummy.radius - me.radius - 2.0))
	await _frames(20)
	var lowest: int = 99
	var below_ok: bool = true
	for i: int in 120:
		await _frames(1)
		lowest = mini(lowest, plate2.count)
		below_ok = below_ok and _mover(dummy).standing_on == box4
	_check(lowest == 3 and below_ok, "壓力板：疊在箱子上（人→人→箱子），2 秒內一直是 3（最少 %d）" % lowest)
	box4.queue_free()
	plate2.needed = old_needed
	me.teleport(Vector2(400, 610))
	dummy.teleport(Vector2(1415, 624))
	await _frames(10)

	# 全員到終點
	var net_round: NetRound = _level.get_node("NetRound")
	var goal: Zone = _level.get_node("Goal")
	me.teleport(goal.global_position)
	await _frames(10)
	_check(net_round.phase == NetRound.Phase.ENDED, "全部的人到終點：這一局結束（過關）")
	_finish()


func _mover(player: NetPlayer) -> PlatformMover:
	return player.get_node("Mover") as PlatformMover


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _wait(done: Callable, seconds: float) -> void:
	var end: float = Time.get_ticks_msec() + seconds * 1000.0
	while not done.call() and Time.get_ticks_msec() < end:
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
		print("[一起過關測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[一起過關測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
