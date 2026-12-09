extends Node
## 平台移動測試（不用連線）：站在地上、往右走、跳起來再落地。
##   godot --headless --path . res://addons/ngdc_net/tests/platform_test.tscn

var _fails: int = 0


func _ready() -> void:
	get_tree().current_scene = null
	var demo: Node = (load("res://addons/ngdc_net/demo/platform/platform_demo.tscn") as PackedScene).instantiate()
	add_child(demo)
	await _frames(60)
	var player: NetPlayer = (demo.get_node("PlayerSpawner") as PlayerSpawner).get_player(1)
	_expect(player != null, "沒連線：生出自己一隻")
	var mover: PlatformMover = player.get_node("Mover") as PlatformMover
	_expect(mover.on_floor, "落在地上（on_floor）")
	var start: Vector2 = player.global_position
	Input.action_press(&"move_right")
	await _frames(30)
	Input.action_release(&"move_right")
	_expect(player.global_position.x > start.x + 40.0, "按右：往右走（%.0f → %.0f）" % [start.x, player.global_position.x])
	await _frames(30)
	var ground_y: float = player.global_position.y
	Input.action_press(&"attack")
	await _frames(2)
	Input.action_release(&"attack")
	var top: float = ground_y
	for i: int in 40:
		await get_tree().physics_frame
		top = minf(top, player.global_position.y)
	_expect(top < ground_y - 60.0, "按空白：跳起來（最高 %.0f 像素）" % (ground_y - top))
	await _frames(60)
	_expect(mover.on_floor and absf(player.global_position.y - ground_y) < 2.0, "落回地上")
	await _climb(demo, player, mover)
	print("[平台移動測試] " + ("全部 PASS" if _fails == 0 else "%d 項 FAIL" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


## 示範關卡的平台一層一層跳得上去（改了平台位置也要過），最上面的得分區會加分
func _climb(demo: Node, player: NetPlayer, mover: PlatformMover) -> void:
	var steps: Array[Rect2] = demo.get_node("Ground").get("obstacles")
	var floor_y: float = player.global_position.y + player.radius
	var current: Rect2 = Rect2(0, floor_y, 1280, 24)
	for i: int in steps.size():
		var target: Rect2 = steps[i]
		var dir: float = 1.0 if i == 0 else signf(target.get_center().x - current.get_center().x)
		var start_x: float = target.position.x - 90.0 if i == 0 else (current.end.x - 10.0 if dir > 0.0 else current.position.x + 10.0)
		player.teleport(Vector2(start_x, current.position.y - player.radius - 1.0))
		await _frames(15)
		var action: StringName = &"move_right" if dir > 0.0 else &"move_left"
		Input.action_press(action)
		Input.action_press(&"attack")
		await _frames(2)
		Input.action_release(&"attack")
		var landed: bool = false
		for frame: int in 90:
			await get_tree().physics_frame
			var at: Vector2 = player.global_position
			if mover.on_floor and absf(at.y + player.radius - target.position.y) < 3.0 and at.x > target.position.x and at.x < target.end.x:
				landed = true
				break
		Input.action_release(action)
		_expect(landed, "跳得上第 %d 層平台" % (i + 1))
		current = target
	await _frames(10)
	var board: ScoreBoard = ScoreBoard.find(demo)
	_expect(board != null and board.score_of(1) >= 1, "最上面的得分區：碰到加分")


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _expect(ok: bool, label: String) -> void:
	print(("  PASS " if ok else "  FAIL ") + label)
	if not ok:
		_fails += 1
