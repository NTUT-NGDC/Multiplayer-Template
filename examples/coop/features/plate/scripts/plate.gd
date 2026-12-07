class_name CoopPlate
extends Zone
## 壓力板：有人站上去，同一組（「第幾組」一樣）的機關門就打開。
## 就是區域（Zone）多一個「第幾組」；也可以照 Zone 的用法把 reached 連到別的地方。
## 跟一般區域不一樣的地方：要「站在上面」才算（腳踩到板子），從旁邊擦到、跳過去不算。

## 第幾組：跟同一組的機關門連在一起
@export_range(1, 8, 1) var group: int = 1

## 感應範圍左右各縮進幾像素（從旁邊擦到不算）
const INSET: float = 6.0
## 腳離板子底多近才算踩著（像素）
const FOOT_GAP: float = 6.0


func _init() -> void:
	super()
	add_to_group("coop_plates")


func _ready() -> void:
	color = CoopGate.group_color(group)
	var shape: CollisionShape2D = CollisionShape2D.new()           # 自己做感應範圍（比畫出來的窄一點），Zone 就不會再做
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(maxf(size.x - INSET * 2.0, 4.0), size.y)
	shape.shape = rect
	add_child(shape)
	super()


## 進來不馬上算：每幀看誰的腳踩在板子上（_physics_process）
func _on_body_entered(_body: Node2D) -> void:
	pass


func _on_body_exited(_body: Node2D) -> void:
	pass


func _physics_process(_delta: float) -> void:
	if not Net.is_host():
		return
	var standing: Array[Node2D] = []
	for body: Node2D in get_overlapping_bodies():
		if body.is_in_group(count_group) and _feet_on_plate(body):
			standing.append(body)
	for body: Node2D in bodies_inside():
		if not standing.has(body):
			super._on_body_exited(body)
	for body: Node2D in standing:
		super._on_body_entered(body)                               # 已經在裡面的不會重算


## 腳（碰撞形狀的底）有沒有踩到板子底下那層
func _feet_on_plate(body: Node2D) -> bool:
	var floor_y: float = global_position.y + size.y / 2.0
	return _bottom_of(body) >= floor_y - FOOT_GAP


func _bottom_of(body: Node2D) -> float:
	for child: Node in body.get_children():
		if child is CollisionShape2D and (child as CollisionShape2D).shape != null:
			var shape: CollisionShape2D = child
			return shape.global_position.y + shape.shape.get_rect().end.y * shape.global_scale.y
	return body.global_position.y


func _draw() -> void:
	var rect: Rect2 = Rect2(-size / 2.0, size)
	var pressed: bool = is_reached()
	var plate: Rect2 = Rect2(rect.position.x, rect.end.y - (4.0 if pressed else 8.0), rect.size.x, 4.0 if pressed else 8.0)   # 踩下去變扁
	draw_rect(plate, color if pressed else color.darkened(0.25))
	draw_rect(plate, color.darkened(0.6), false, 2.0)
	if _label == null:
		_label = NetLabel.make(self, Vector2(-100, -size.y / 2.0 - 26), 200)
	_label.text = "%d/%d 人" % [count, needed_count()] if needed_count() > 1 else ""   # 一個人就夠的不寫
