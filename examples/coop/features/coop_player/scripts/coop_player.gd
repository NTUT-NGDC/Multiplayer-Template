extends NetPlayer
## 合作範例的玩家：方塊（圓的疊不住，方塊才能疊羅漢）。其他跟 NetPlayer 一樣。


func _draw() -> void:
	var half: float = radius
	var rect: Rect2 = Rect2(-half, -half, half * 2.0, half * 2.0)
	draw_rect(rect, color)
	draw_rect(rect, Color.WHITE if is_me() else color.darkened(0.5), false, 3.0 if is_me() else 2.0)
	draw_circle(Vector2(half * 0.35, -half * 0.2), half * 0.15, Color.BLACK)     # 眼睛
	draw_circle(Vector2(-half * 0.15, -half * 0.2), half * 0.15, Color.BLACK)
