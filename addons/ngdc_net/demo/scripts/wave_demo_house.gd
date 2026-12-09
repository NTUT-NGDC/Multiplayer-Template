extends Node2D
## 示範用房子：史萊姆會往這裡衝，碰到就扣 1 血。血量用底下的 Stat（主機扣，每台同步），頭上畫血條。
## 血量歸零的 depleted 在關卡裡接到 NetRound.end_round（房子被攻破）。

## 房子多大（像素，史萊姆碰到這個範圍就算撞到）
@export_range(20.0, 200.0, 1.0, "suffix:px") var radius: float = 44.0
## 房子顏色
@export var color: Color = Color(0.85, 0.62, 0.38)

@onready var hp: Stat = $Stat


func _enter_tree() -> void:
	add_to_group("wave_demo_house")


func _ready() -> void:
	hp.changed.connect(func(_v: float) -> void: queue_redraw())


## 主機用：被史萊姆撞到
func hit(amount: float = 1.0) -> void:
	hp.damage(amount)


func _draw() -> void:
	var r: float = radius
	draw_rect(Rect2(-r, -r * 0.4, r * 2.0, r * 1.4), color)                       # 牆
	draw_colored_polygon(PackedVector2Array([Vector2(-r * 1.2, -r * 0.4), Vector2(r * 1.2, -r * 0.4), Vector2(0, -r * 1.3)]), color.darkened(0.35))  # 屋頂
	draw_rect(Rect2(-r * 0.22, r * 0.35, r * 0.44, r * 0.65), color.darkened(0.55)) # 門
	var bar: Rect2 = Rect2(-r, -r * 1.3 - 22.0, r * 2.0, 10.0)
	draw_rect(bar, Color(0, 0, 0, 0.6))
	var left: float = hp.ratio() if hp != null else 1.0
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * left, bar.size.y)), Color(0.4, 0.9, 0.4).lerp(Color(0.95, 0.3, 0.3), 1.0 - left))
