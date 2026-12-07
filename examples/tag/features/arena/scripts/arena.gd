@tool
class_name TagArena
extends StaticBody2D
## 場地：外圍一圈牆＋幾塊障礙物。在檢查器改大小、加障礙物（編輯器裡直接看得到）。

## 場地大小（像素），左上角在這個節點的位置
@export var size: Vector2 = Vector2(1280, 720):
	set(value):
		size = value
		_rebuild()
## 牆的厚度
@export_range(8, 200, 1, "suffix:px") var wall_thickness: float = 16.0
## 障礙物（每一塊是一個長方形：位置 x、y，寬、高）
@export var obstacles: Array[Rect2] = []:
	set(value):
		obstacles = value
		_rebuild()
## 地板顏色
@export var floor_color: Color = Color(0.17, 0.19, 0.23)
## 牆和障礙物的顏色
@export var wall_color: Color = Color(0.42, 0.45, 0.52)


func _ready() -> void:
	add_to_group("arena")
	_rebuild()


## 外牆裡面的範圍（全域座標）。幽靈穿牆時用它擋在場地裡
func inner_rect() -> Rect2:
	return Rect2(global_position + Vector2(wall_thickness, wall_thickness), size - Vector2(wall_thickness, wall_thickness) * 2.0)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child: Node in get_children():
		if child is CollisionShape2D:
			remove_child(child)
			child.queue_free()
	for rect: Rect2 in _wall_rects():
		var shape: CollisionShape2D = CollisionShape2D.new()
		var box: RectangleShape2D = RectangleShape2D.new()
		box.size = rect.size
		shape.shape = box
		shape.position = rect.get_center()
		add_child(shape)
	queue_redraw()


func _wall_rects() -> Array[Rect2]:
	var t: float = wall_thickness
	var rects: Array[Rect2] = [
		Rect2(0, 0, size.x, t), Rect2(0, size.y - t, size.x, t),
		Rect2(0, 0, t, size.y), Rect2(size.x - t, 0, t, size.y),
	]
	rects.append_array(obstacles)
	return rects


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), floor_color)
	for rect: Rect2 in _wall_rects():
		draw_rect(rect, wall_color)
