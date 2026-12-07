@tool
class_name CoopGround
extends StaticBody2D
## 地形：左右兩邊的牆＋一塊一塊的地面、平台（上下沒有牆：掉下去就會死）。
## 在檢查器改大小、加地形；關卡編輯器畫的也是存在這裡。

## 關卡大小（像素），左上角在這個節點的位置
@export var size: Vector2 = Vector2(3840, 720):
	set(value):
		size = value
		_rebuild()
## 左右牆的厚度
@export_range(8, 200, 1, "suffix:px") var wall_thickness: float = 16.0
## 地形（每一塊是一個長方形：位置 x、y，寬、高）
@export var blocks: Array[Rect2] = []:
	set(value):
		blocks = value
		_rebuild()
## 背景顏色
@export var sky_color: Color = Color(0.16, 0.2, 0.28)
## 地形顏色
@export var ground_color: Color = Color(0.45, 0.38, 0.3)


func _ready() -> void:
	add_to_group("ground")
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child: Node in get_children():
		if child is CollisionShape2D:
			remove_child(child)
			child.queue_free()
	for rect: Rect2 in _solid_rects():
		var shape: CollisionShape2D = CollisionShape2D.new()
		var box: RectangleShape2D = RectangleShape2D.new()
		box.size = rect.size
		shape.shape = box
		shape.position = rect.get_center()
		add_child(shape)
	queue_redraw()


func _solid_rects() -> Array[Rect2]:
	var t: float = wall_thickness
	var rects: Array[Rect2] = [Rect2(0, -size.y, t, size.y * 2.0), Rect2(size.x - t, -size.y, t, size.y * 2.0)]   # 左右牆往上加高，跳不出去
	rects.append_array(blocks)
	return rects


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), sky_color)
	for rect: Rect2 in _solid_rects():
		draw_rect(rect.intersection(Rect2(Vector2(0, -size.y), size * Vector2(1, 2))), ground_color)
	for rect: Rect2 in blocks:                                    # 地面上面一條亮邊，比較好看出哪裡可以站
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), ground_color.lightened(0.3))
