extends Area2D
## 示範用史萊姆：主機控制，直直往房子衝（不理玩家），撞到房子扣 1 血後消失；
## 半路被玩家碰到就消失（清掉）。關卡裡沒有房子時改成追最近的玩家。位置由 NetSync 同步。

## 移動速度（像素／秒）
@export var speed: float = 85.0
## 圓的半徑（像素）
@export_range(6.0, 64.0, 1.0, "suffix:px") var radius: float = 16.0
## 史萊姆顏色
@export var color: Color = Color(0.45, 0.88, 0.42)


func _physics_process(delta: float) -> void:
	if not Net.is_host() or not NetRound.is_playing(self):
		return
	for body: Node2D in get_overlapping_bodies():
		var player: NetPlayer = body as NetPlayer
		if player != null and player.collision_layer != 0:
			queue_free()
			return
	var house: Node2D = get_tree().get_first_node_in_group("wave_demo_house") as Node2D
	if house != null:
		var reach: float = float(house.get("radius")) + radius
		if global_position.distance_to(house.global_position) <= reach:
			house.call("hit", 1.0)
			queue_free()
			return
		global_position = global_position.move_toward(house.global_position, speed * delta)
		return
	var target: NetPlayer = _nearest_player()
	if target != null:
		global_position = global_position.move_toward(target.global_position, speed * delta)


func _nearest_player() -> NetPlayer:
	var best: NetPlayer = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player == null or player.is_queued_for_deletion() or player.collision_layer == 0:
			continue
		var dist: float = global_position.distance_squared_to(player.global_position)
		if dist < best_dist:
			best_dist = dist
			best = player
	return best


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, color.darkened(0.45), 2.0)
	draw_circle(Vector2(-radius * 0.28, -radius * 0.15), radius * 0.15, Color.BLACK)
	draw_circle(Vector2(radius * 0.28, -radius * 0.15), radius * 0.15, Color.BLACK)
