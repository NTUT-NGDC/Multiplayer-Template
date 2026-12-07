class_name CoopChain
extends Node2D
## 鏈子：玩家照順序兩兩綁在一起（1P＋2P、3P＋4P；單數的話最後一個跟前一組綁）。
## 離太遠，主機把兩個人往中間拉；每台畫一條線。等復活的人不拉。
## 綁在一起的人互相設成 meta「partner」，Respawner 選「隊友頭上」時會先找他。

## 要不要綁（關掉就是一般的合作）
@export var enabled: bool = true
## 鏈子多長（像素）：超過才會拉
@export_range(32, 600, 8, "suffix:px") var length: float = 128.0
## 拉多用力（越大越不會被拉長）
@export_range(1.0, 60.0, 1.0) var stiffness: float = 18.0
## 線的顏色
@export var color: Color = Color(0.85, 0.85, 0.9)


func _ready() -> void:
	top_level = true
	z_index = 5


## 綁在一起的組：[[甲, 乙], [丙, 丁]]（每台算出來都一樣）
func pairs() -> Array[Array]:
	var result: Array[Array] = []
	if not enabled:
		return result
	var players: Array[NetPlayer] = []
	for node: Node in get_tree().get_nodes_in_group("players"):
		players.append(node as NetPlayer)
	var order: Array[int] = Net.game_player_ids()
	players.sort_custom(func(a: NetPlayer, b: NetPlayer) -> bool: return _rank(order, a.peer_id) < _rank(order, b.peer_id))
	for i: int in range(0, players.size() - 1, 2):
		result.append([players[i], players[i + 1]])
	if players.size() % 2 == 1 and players.size() >= 3:
		result.append([players[players.size() - 2], players[players.size() - 1]])
	return result


static func _rank(order: Array[int], id: int) -> int:
	var at: int = order.find(id)
	return at if at >= 0 else 10000 + absi(id)                    # 假人排在後面


func _physics_process(delta: float) -> void:
	queue_redraw()
	if not Net.is_host():
		return
	for pair: Array in pairs():
		var a: NetPlayer = pair[0]
		var b: NetPlayer = pair[1]
		a.set_meta(&"partner", b)
		if not b.has_meta(&"partner") or b.get_meta(&"partner") == null:
			b.set_meta(&"partner", a)
		if not a.visible or not b.visible or a.freeze or b.freeze:   # 等復活的人不拉
			continue
		var offset: Vector2 = b.global_position - a.global_position
		var distance: float = offset.length()
		if distance <= length or distance < 0.01:
			continue
		var direction: Vector2 = offset / distance
		var pull: Vector2 = direction * (distance - length) * stiffness * delta * 10.0
		var apart: float = (b.linear_velocity - a.linear_velocity).dot(direction)
		if apart > 0.0:                                           # 還在往外跑：兩個人都把往外的速度扣掉一半
			a.linear_velocity += direction * apart * 0.5
			b.linear_velocity -= direction * apart * 0.5
		a.linear_velocity += pull
		b.linear_velocity -= pull


func _draw() -> void:
	for pair: Array in pairs():
		var a: NetPlayer = pair[0]
		var b: NetPlayer = pair[1]
		if not a.visible or not b.visible:
			continue
		var tight: bool = a.global_position.distance_to(b.global_position) >= length - 4.0
		draw_line(a.global_position, b.global_position, color if not tight else color.lerp(Color(1, 0.5, 0.4), 0.6), 3.0)
