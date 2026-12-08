class_name CoopCamera
extends Camera2D
## 合作的鏡頭：照到全部的人，走太開就拉遠（每台自己算，只影響畫面）。
## 不會照到關卡外面（地形 CoopGround 的範圍）。

## 人跟畫面邊緣至少留多少（像素）
@export var margin: Vector2 = Vector2(240, 160)
## 最遠拉到多遠（越小看越多）
@export_range(0.2, 1.0, 0.05) var min_zoom: float = 0.5
## 最近（1＝原本大小）
@export_range(0.5, 3.0, 0.05) var max_zoom: float = 1.0
## 跟得多快
@export_range(1.0, 20.0, 0.5) var smoothing: float = 5.0

var _first: bool = true


func _ready() -> void:
	make_current()


func _physics_process(delta: float) -> void:                      # 跟角色一樣在物理幀動（物理插值會補中間，畫面才順）
	var box: Rect2 = Rect2()
	var found: bool = false
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: Node2D = node as Node2D
		if not player.visible:
			continue
		box = Rect2(player.global_position, Vector2.ZERO) if not found else box.expand(player.global_position)
		found = true
	if not found:
		return
	var screen: Vector2 = get_viewport_rect().size
	var need: Vector2 = box.size + margin * 2.0
	var fit: float = clampf(minf(screen.x / need.x, screen.y / need.y), min_zoom, max_zoom)
	var ground: CoopGround = get_tree().get_first_node_in_group("ground") as CoopGround
	var target: Vector2 = box.get_center()
	if ground != null:
		var area: Rect2 = Rect2(ground.global_position, ground.size)
		fit = maxf(fit, maxf(screen.x / area.size.x, screen.y / area.size.y))   # 不要拉到比關卡還大
		var half: Vector2 = screen / fit / 2.0
		target = target.clamp(area.position + half, area.end - half) if area.size.x > half.x * 2.0 else area.get_center()
		if area.size.y <= half.y * 2.0:
			target.y = area.get_center().y
	var weight: float = 1.0 if _first else 1.0 - exp(-smoothing * delta)
	zoom = zoom.lerp(Vector2(fit, fit), weight)
	global_position = global_position.lerp(target, weight)
	if _first:
		reset_physics_interpolation()                             # 一開始直接在大家中間，不要滑過來
	_first = false
