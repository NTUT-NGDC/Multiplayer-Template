class_name Portal
extends Area2D
## 傳送門：走進去，從另一個地方出來。玩家在操作它的那台判斷、箱子之類在主機判斷；每台都會收到 teleported。
##
## 用法：拖兩個 portal.tscn 進關卡，「第幾組」填一樣的數字，就是互通的（雙向）。
##   想要單向：「傳到哪」指另一個門或一個 Marker2D（填了「傳到哪」就不看組）。
##   剛傳過來的人要先走出這個門，才會再被傳回去（不會來回彈）。
## 範圍：底下沒有 CollisionShape2D 的話，自動做一個圓（「大小」）。

## 有東西被傳送了（每台都會收到）
signal teleported(body: Node2D)

@export_group("規則")
## 第幾組：同一組的兩個傳送門互通。0＝不分組（用「傳到哪」）
@export_range(0, 99, 1) var group: int = 0
## 傳到哪（另一個傳送門，或任何 Node2D 的位置）。填了就不看「第幾組」
@export var target: NodePath
## 傳哪個群組的東西（預設只傳玩家）
@export var teleport_group: StringName = &"players"
## 保留原本的速度（不打勾就停下來）
@export var keep_velocity: bool = true

@export_group("外觀")
## 大小（半徑，像素，底下沒有 CollisionShape2D 時用）
@export_range(8, 200, 1, "suffix:px") var radius: float = 28.0:
	set(value):
		radius = value
		queue_redraw()
## 顏色
@export var color: Color = Color(0.75, 0.45, 1.0):
	set(value):
		color = value
		queue_redraw()
## 上面的字（空著就不顯示）
@export var label: String = ""

const GRACE: float = 0.2                                          # 剛傳過來的，至少等這麼久才算走出去

var _arrived: Dictionary = {}                                     # 剛傳過來的東西 → 已經過了幾秒
var _spin: float = 0.0


func _init() -> void:
	add_to_group("portals")
	collision_layer = 0
	collision_mask = 5                                            # 偵測第 1 層（箱子之類）和第 3 層（玩家）


func _ready() -> void:
	var has_shape: bool = false
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			has_shape = true
	if not has_shape:
		var collision: CollisionShape2D = CollisionShape2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = radius
		collision.shape = circle
		add_child(collision)
	if label != "":
		NetLabel.make(self, Vector2(-100, -radius - 30), 200).text = label


## 傳到哪（「傳到哪」指的那個，或同一組的另一個傳送門；都沒有＝null）
func destination() -> Node2D:
	if not target.is_empty():
		return get_node_or_null(target) as Node2D
	if group > 0 and is_inside_tree():
		for node: Node in get_tree().get_nodes_in_group("portals"):
			if node != self and (node as Portal).group == group:
				return node as Node2D
	return null


func _physics_process(delta: float) -> void:
	_spin = fmod(_spin + delta * 2.0, TAU)
	queue_redraw()
	var inside: Array[Node2D] = get_overlapping_bodies()
	for body: Object in _arrived.keys():
		_arrived[body] += delta
		if not is_instance_valid(body) or (_arrived[body] > GRACE and not inside.has(body)):
			_arrived.erase(body)
	var to: Node2D = destination()
	if to == null:
		return
	for body: Node2D in inside:
		if _arrived.has(body) or not body.is_in_group(teleport_group) or not NetPlayer.moves_here(body):
			continue
		if body is NetPlayer and ((body as NetPlayer).collision_layer == 0 or (body as NetPlayer).is_held()):   # 等復活的人（和幽靈）碰不到東西
			continue
		_send(body, to)


func _send(body: Node2D, to: Node2D) -> void:
	var other: Portal = to as Portal
	if other != null:
		other._arrived[body] = 0.0                                # 到了那邊先不要被傳回來
	var rigid: RigidBody2D = body as RigidBody2D
	var velocity: Vector2 = rigid.linear_velocity if rigid != null and keep_velocity else Vector2.ZERO
	if body is NetPlayer:
		(body as NetPlayer).teleport(to.global_position)
	elif rigid != null:
		rigid.global_position = to.global_position
		PhysicsServer2D.body_set_state(rigid.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rigid.global_rotation, to.global_position))
	else:
		body.global_position = to.global_position
	(body as Node2D).reset_physics_interpolation()                # 直接出現在那裡，不要滑過去
	if rigid != null:
		rigid.linear_velocity = velocity
		PhysicsServer2D.body_set_state(rigid.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, velocity)
	Net.emit_everywhere(self, &"teleported", [body])


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, Color(color, 0.25))
	for i: int in 3:                                              # 轉圈的弧
		var start: float = _spin + i * TAU / 3.0
		draw_arc(Vector2.ZERO, radius * (0.45 + 0.25 * i), start, start + PI * 0.9, 16, color, 3.0)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, color, 2.0)
