extends Node
## 平台移動測試（不用連線）：站在地上、往右走、跳起來再落地。
##   godot --headless --path . res://addons/ngdc_net/tests/platform_test.tscn

var _fails: int = 0


func _ready() -> void:
	get_tree().current_scene = null
	var demo: Node = (load("res://addons/ngdc_net/demo/platform_demo.tscn") as PackedScene).instantiate()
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
	print("[平台移動測試] " + ("全部 PASS" if _fails == 0 else "%d 項 FAIL" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _expect(ok: bool, label: String) -> void:
	print(("  PASS " if ok else "  FAIL ") + label)
	if not ok:
		_fails += 1
