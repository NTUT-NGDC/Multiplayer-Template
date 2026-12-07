@tool
class_name CoopGate
extends StaticBody2D
## 機關門：同一組（「第幾組」一樣）的壓力板有人站，門就打開。主機判斷，每台同步。
## 拖 gate.tscn 和 plate.tscn 進關卡，兩個的「第幾組」填一樣的數字（顏色也會一樣）。

## 開了、關了（每台都會收到）
signal opened_changed(opened: bool)

## 每一組的顏色（第 1 組用第一個……）
const GROUP_COLORS: Array[Color] = [
	Color(0.95, 0.75, 0.25), Color(0.35, 0.75, 1.0), Color(0.9, 0.45, 0.85), Color(0.5, 0.9, 0.5),
	Color(1.0, 0.55, 0.35), Color(0.7, 0.6, 1.0), Color(0.4, 0.95, 0.9), Color(0.95, 0.95, 0.95),
]

## 門的大小（像素）。直的門寬小高大，橫的門寬大高小
@export var size: Vector2 = Vector2(16, 96):
	set(value):
		size = value
		_rebuild()
## 第幾組：跟同一組的壓力板連在一起
@export_range(1, 8, 1) var group: int = 1:
	set(value):
		group = value
		queue_redraw()
## 要每一塊壓力板都有人才開（關掉＝任一塊有人就開）
@export var need_all: bool = false
## 開了就不會再關
@export var stay_open: bool = false

## 開著嗎（主機改，每台同步）
var opened: bool = false:
	set(value):
		if opened == value:
			return
		opened = value
		_update_collision()
		queue_redraw()
		if not Engine.is_editor_hint():
			opened_changed.emit(opened)

var _shape: CollisionShape2D


static func group_color(number: int) -> Color:
	return GROUP_COLORS[(number - 1) % GROUP_COLORS.size()]


func _init() -> void:
	collision_layer = 1                                           # 跟地形一樣：擋玩家
	collision_mask = 0
	if Engine.is_editor_hint():
		return
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["opened"]
	add_child(sync)


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape == null:
		_shape = CollisionShape2D.new()
		add_child(_shape)
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = size
	_shape.shape = box
	_update_collision()
	queue_redraw()


func _update_collision() -> void:
	if _shape != null:
		_shape.set_deferred("disabled", opened and not Engine.is_editor_hint())


## 同一組的壓力板
func plates() -> Array[CoopPlate]:
	var result: Array[CoopPlate] = []
	for node: Node in get_tree().get_nodes_in_group("coop_plates"):
		if (node as CoopPlate).group == group:
			result.append(node as CoopPlate)
	return result


func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint() or not Net.is_host() or (stay_open and opened):
		return
	var list: Array[CoopPlate] = plates()
	var pressed: int = list.filter(func(plate: CoopPlate) -> bool: return plate.is_reached()).size()
	opened = pressed > 0 and (pressed == list.size() or not need_all)


func _draw() -> void:
	var rect: Rect2 = Rect2(-size / 2.0, size)
	var color: Color = group_color(group)
	if opened:
		draw_rect(rect, Color(color, 0.15))
		draw_rect(rect, Color(color, 0.5), false, 2.0)
	else:
		draw_rect(rect, color.darkened(0.3))
		for i: int in range(1, int(maxf(size.x, size.y) / 16.0)):                     # 一格一條線，看起來像柵欄
			if size.y > size.x:
				draw_line(Vector2(rect.position.x, rect.position.y + i * 16), Vector2(rect.end.x, rect.position.y + i * 16), color.darkened(0.55), 2.0)
			else:
				draw_line(Vector2(rect.position.x + i * 16, rect.position.y), Vector2(rect.position.x + i * 16, rect.end.y), color.darkened(0.55), 2.0)
		draw_rect(rect, color.darkened(0.6), false, 2.0)
	# 不寫組號（玩家會看成「要幾個人」）：只靠顏色配對，組號在編輯器裡看
