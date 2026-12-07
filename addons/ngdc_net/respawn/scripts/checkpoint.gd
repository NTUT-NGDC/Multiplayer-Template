@tool
class_name Checkpoint
extends Area2D
## 重生旗：有玩家碰到就插起來，之後死掉的人從最後插起來的那一支復活（要有 Respawner）。
## 主機判斷，每台同步。拖 checkpoint.tscn 進關卡，放在地上（旗子的底＝這個節點下面一點）。

## 插起來了（每台都會收到）
signal activated(by: NetPlayer)

## 大小（像素）：碰到這個範圍就算
@export var size: Vector2 = Vector2(32, 96):
	set(value):
		size = value
		_rebuild()
## 插起來之後的顏色
@export var color: Color = Color(0.35, 0.9, 0.45)

## 插起來了嗎（主機改，每台同步）
var active: bool = false:
	set(value):
		active = value
		queue_redraw()
## 第幾個插起來的（主機用：最後插的那支最優先）
var order: int = -1

static var _count: int = 0
var _shape: CollisionShape2D


func _init() -> void:
	collision_layer = 0
	collision_mask = 4                                            # 只看玩家（第 3 層）
	if Engine.is_editor_hint():
		return
	add_to_group("checkpoints")
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["active"]
	add_child(sync)


func _ready() -> void:
	_rebuild()
	if not Engine.is_editor_hint() and Net.is_host():
		body_entered.connect(_on_body_entered)


## 從這支旗子復活的位置（旗子中間，離地一點）
func spawn_position() -> Vector2:
	return global_position + Vector2(0, size.y / 2.0 - 24.0)


func _on_body_entered(body: Node2D) -> void:
	var player: NetPlayer = body as NetPlayer
	if player == null or active:
		return
	_count += 1
	order = _count
	active = true
	Net.emit_everywhere(self, &"activated", [player])


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape == null:
		_shape = CollisionShape2D.new()
		add_child(_shape)
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = size
	_shape.shape = box
	queue_redraw()


func _draw() -> void:
	var bottom: float = size.y / 2.0
	var top: float = -size.y / 2.0 + 4.0
	draw_line(Vector2(-6, bottom), Vector2(-6, top), Color(0.85, 0.85, 0.85), 3.0)          # 旗桿
	var flag: PackedVector2Array = [Vector2(-5, top), Vector2(16, top + 10), Vector2(-5, top + 20)]
	draw_colored_polygon(flag, color if active else Color(0.5, 0.5, 0.55))
