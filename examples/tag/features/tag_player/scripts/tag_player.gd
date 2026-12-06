extends NetPlayer
## 鬼抓人的玩家：跟一般連線玩家一樣，鬼的頭上多兩隻紅角、外圈變紅。


func _draw() -> void:
	super._draw()
	if role != TagRules.IT:
		return
	var red: Color = Color(1.0, 0.25, 0.2)
	draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 32, red, 4.0)
	for side: float in [-1.0, 1.0]:                                 # 兩隻角
		var base: Vector2 = Vector2(side * radius * 0.5, -radius * 0.8)
		draw_colored_polygon(PackedVector2Array([base + Vector2(-5, 0), base + Vector2(5, 0), base + Vector2(side * 6, -14)]), red)
