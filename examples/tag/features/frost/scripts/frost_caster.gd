class_name FrostCaster
extends Node2D
## 寒氣：出局的幽靈按動作鍵（1P 空白鍵、2P 右 Ctrl），在自己的位置放一圈寒氣，
## 圈裡還在玩的人會變慢。讓出局的人也有事做。
## 主機判斷誰按了；每台都會收到事件「寒氣」（by、x、y），畫出藍色的圈。
## 圈裡的人在操作他的那台變慢（移動是那台算的）。
## 放在關卡裡一個就好。變慢是呼叫玩家的 slow(倍率, 秒數)（TagPlayer 有）。

@export_group("寒氣")
## 哪個角色能放（出局的人）
@export var caster_role: String = "出局"
## 圈的半徑（像素）
@export_range(20, 400, 5, "suffix:px") var radius: float = 90.0
## 圈留在地上幾秒
@export_range(0.2, 10.0, 0.1, "suffix:秒") var lasts: float = 2.0
## 圈裡的人速度剩多少（0.5＝慢一半）
@export_range(0.0, 1.0, 0.05) var slow_factor: float = 0.5
## 放完要等幾秒才能再放
@export_range(0.5, 60.0, 0.5, "suffix:秒") var cooldown: float = 10.0

## 地上的圈：[位置, 剩幾秒]
var _fields: Array = []
## 每個人上次放的時間（Time.get_ticks_msec，每台自己記，HUD 顯示冷卻用）
var _last_cast: Dictionary = {}


func _ready() -> void:
	top_level = true
	z_index = -1                                                  # 畫在玩家底下
	Net.instance().event.connect(_on_event)


## 這個玩家還要等幾秒才能放（0＝可以放）
func cooldown_left(peer_id: int) -> float:
	if not _last_cast.has(peer_id):
		return 0.0
	return maxf(cooldown - (Time.get_ticks_msec() - int(_last_cast[peer_id])) / 1000.0, 0.0)


func _physics_process(delta: float) -> void:
	for field: Array in _fields:
		field[1] = float(field[1]) - delta
	_fields = _fields.filter(func(field: Array) -> bool: return float(field[1]) > 0.0)
	queue_redraw()
	if not NetRound.is_playing(self):
		return
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player == null or player.input == null:
			continue
		if player.role == caster_role:
			if Net.is_host() and player.input.action_pressed() and cooldown_left(player.peer_id) <= 0.0:
				Net.send("寒氣", {"by": player.peer_id, "x": player.global_position.x, "y": player.global_position.y})
			continue
		if not player.is_simulated():
			continue
		for field: Array in _fields:                              # 站在圈裡就變慢
			if player.global_position.distance_to(field[0]) <= radius and player.has_method("slow"):
				player.call("slow", slow_factor, 0.25)


## 每台都會收到：畫圈、記冷卻
func _on_event(event_name: String, data: Dictionary, _from_id: int) -> void:
	if event_name != "寒氣":
		return
	_last_cast[int(data["by"])] = Time.get_ticks_msec()
	_fields.append([Vector2(float(data["x"]), float(data["y"])), lasts])


func _draw() -> void:
	for field: Array in _fields:
		var at: Vector2 = field[0]
		var fade: float = clampf(float(field[1]) / lasts, 0.0, 1.0)
		draw_circle(at, radius, Color(0.55, 0.85, 1.0, 0.25 * fade + 0.05))
		draw_arc(at, radius, 0.0, TAU, 48, Color(0.75, 0.95, 1.0, 0.8 * fade), 3.0)
		for i: int in 6:                                          # 雪花線
			var dir: Vector2 = Vector2.from_angle(TAU * i / 6.0 + fade)
			draw_line(at + dir * radius * 0.2, at + dir * radius * 0.6, Color(1, 1, 1, 0.6 * fade), 2.0)
