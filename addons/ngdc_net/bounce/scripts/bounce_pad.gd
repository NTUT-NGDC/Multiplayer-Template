class_name BouncePad
extends Area2D
## 彈跳板：踩上去（碰到）就被彈出去。平台遊戲往上彈，俯視角可以往任何方向推。
## 玩家在操作它的那台判斷（馬上彈，不用等主機）、箱子之類在主機判斷；每台都會收到 bounced。
##
## 用法：拖 bounce_pad.tscn 進關卡，調「力道」「方向」「大小」。
##   方向是板子自己的方向：把整個彈跳板轉 90 度，就變成往旁邊彈
## 範圍：底下沒有 CollisionShape2D 的話，自動做一個長方形（「大小」）。

## 有人被彈出去（每台都會收到）
signal bounced(body: Node2D)

@export_group("規則")
## 彈出去的速度（像素／秒）。平台角色跳一下大約 640
@export_range(50, 4000, 10, "suffix:px/s") var strength: float = 1100.0
## 往哪彈（板子自己的方向，(0, -1)＝往上）
@export var direction: Vector2 = Vector2(0, -1):
	set(value):
		direction = value
		queue_redraw()
## 彈哪個群組的東西（預設只彈玩家）
@export var bounce_group: StringName = &"players"
## 同一個東西多久才能再彈一次
@export_range(0.05, 2.0, 0.05, "suffix:秒") var cooldown: float = 0.25

@export_group("外觀")
## 大小（像素，底下沒有 CollisionShape2D 時用）
@export var size: Vector2 = Vector2(80, 16):
	set(value):
		size = value
		queue_redraw()
## 顏色
@export var color: Color = Color(0.3, 0.85, 1.0):
	set(value):
		color = value
		queue_redraw()

var _waits: Dictionary = {}                                       # 東西 → 還要等幾秒
var _squash: float = 0.0


func _init() -> void:
	collision_layer = 0
	collision_mask = 5                                            # 偵測第 1 層（箱子之類）和第 3 層（玩家）
	bounced.connect(func(_body: Node2D) -> void:
		_squash = 0.15
		queue_redraw())


func _ready() -> void:
	var has_shape: bool = false
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			has_shape = true
	if not has_shape:
		var collision: CollisionShape2D = CollisionShape2D.new()
		var rect: RectangleShape2D = RectangleShape2D.new()
		rect.size = size
		collision.shape = rect
		add_child(collision)


func _physics_process(delta: float) -> void:
	if _squash > 0.0:
		_squash -= delta
		queue_redraw()
	for body: Object in _waits.keys():
		_waits[body] -= delta
		if _waits[body] <= 0.0 or not is_instance_valid(body):
			_waits.erase(body)
	for body: Node2D in get_overlapping_bodies():
		if _waits.has(body) or not body.is_in_group(bounce_group) or not NetPlayer.moves_here(body):
			continue
		if body is NetPlayer and ((body as NetPlayer).collision_layer == 0 or (body as NetPlayer).is_held()):   # 等復活的人（和幽靈）碰不到東西
			continue
		var rigid: RigidBody2D = body as RigidBody2D
		if rigid == null:
			continue
		var dir: Vector2 = global_transform.basis_xform(direction).normalized()
		var velocity: Vector2 = rigid.linear_velocity
		velocity += dir * (strength - velocity.dot(dir))          # 這個方向的速度換成「力道」，其他方向不變
		rigid.linear_velocity = velocity
		_waits[body] = cooldown
		Net.emit_everywhere(self, &"bounced", [body])


func _draw() -> void:
	var squash: float = 0.5 if _squash > 0.0 else 1.0
	var dir: Vector2 = direction.normalized() if direction != Vector2.ZERO else Vector2.UP
	var rect: Rect2 = Rect2(-size / 2.0, size)
	if absf(dir.y) >= absf(dir.x):                                # 被踩的時候往下扁一點
		rect = Rect2(Vector2(-size.x / 2.0, size.y / 2.0 - size.y * squash), Vector2(size.x, size.y * squash)) if dir.y < 0 else Rect2(-size / 2.0, Vector2(size.x, size.y * squash))
	draw_rect(rect, color)
	draw_rect(rect, color.darkened(0.45), false, 2.0)
	var side: Vector2 = dir.orthogonal() * 10.0
	for i: int in 2:                                              # 兩個箭頭
		var tip: Vector2 = dir * (minf(size.x, size.y) * 0.5 + 14.0 + i * 11.0)
		draw_polyline(PackedVector2Array([tip - dir * 9.0 + side, tip, tip - dir * 9.0 - side]), Color(color, 0.85), 3.0)
