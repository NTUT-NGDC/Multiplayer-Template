class_name Respawner
extends Node
## 重生：玩家掉下去或被打到（呼叫 kill(玩家)），過幾秒復活。主機判斷，每台同步。
## 掉下去是操作那隻角色的電腦先發現（位置是它算的），告訴主機。
## 一個關卡放一個。等復活的時候玩家看不見、碰不到東西。
##
## 復活在哪裡（「在哪裡復活」）：
##   重生點：最後一個有人碰過的重生旗（checkpoint.tscn）；還沒碰過就回出生的地方
##   隊友頭上：像 Pico Park，從一個站在地上的隊友頭上掉下來（平台遊戲用）；
##     隊友的 meta「partner」有指定人（例如綁在一起的鏈子）就先找他；頭上沒空位、沒人站在地上，就回重生點
##
## 用法：拖 respawner.tscn 進關卡；巡邏怪的 touched_player 連到這裡的 kill。

## 有人死掉了（每台都會收到）
signal died(player: NetPlayer)
## 有人復活了（每台都會收到）
signal respawned(player: NetPlayer)

enum Place { CHECKPOINT, TEAMMATE }

@export_group("規則")
## 過幾秒復活
@export_range(0.0, 10.0, 0.1, "suffix:秒") var delay: float = 1.5
## 在哪裡復活：最後碰過的重生旗，或從站在地上的隊友頭上掉下來
@export_enum("重生點", "隊友頭上") var place: int = Place.CHECKPOINT
## 掉下去會死嗎（平台遊戲用）
@export var check_fall: bool = true
## 掉到這個高度以下就算掉下去（像素，關卡座標，往下是正的）
@export var fall_y: float = 900.0
## 從隊友頭上多高的地方出現（像素）
@export_range(16, 400, 1, "suffix:px") var drop_height: float = 96.0

## 等復活的玩家編號（主機改，每台同步）
var waiting: PackedInt32Array = PackedInt32Array():
	set(value):
		waiting = value
		_show_waiting()

## 主機：編號 → 還要幾秒復活
var _timers: Dictionary = {}
## 主機：編號 → 一開始出生的地方（沒有重生旗時回這裡）
var _starts: Dictionary = {}
## 主機：編號 → 死掉的地方
var _died_at: Dictionary = {}
## 客戶端：編號 → 上次跟主機說掉下去的時間（不要每幀都說）
var _reported: Dictionary = {}


func _init() -> void:
	add_to_group("respawner")
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["waiting"]
	add_child(sync)


## 主機用：這個玩家死掉，過「幾秒復活」後復活（已經在等的、一局沒在玩的不算）
func kill(player: Node) -> void:
	var body: NetPlayer = player as NetPlayer
	if not Net.is_host() or body == null or is_waiting(body) or not NetRound.is_playing(self):
		return
	_died_at[body.peer_id] = body.global_position
	body.hold()                                                   # 停住、碰不到東西（也會通知操作它的那台）
	_timers[body.peer_id] = delay
	var list: PackedInt32Array = waiting.duplicate()
	list.append(body.peer_id)
	waiting = list
	Net.emit_everywhere(self, &"died", [body])


## 這個玩家正在等復活嗎
func is_waiting(player: NetPlayer) -> bool:
	return player != null and waiting.has(player.peer_id)


func _physics_process(delta: float) -> void:
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if not _starts.has(player.peer_id) and player.is_inside_tree():
			_starts[player.peer_id] = player.global_position
		if check_fall and player.is_simulated() and not is_waiting(player) and not player.is_held() and player.global_position.y > fall_y:
			_fell(player)
	if not Net.is_host():
		return
	for id: int in _timers.keys():
		_timers[id] = float(_timers[id]) - delta
		if float(_timers[id]) <= 0.0:
			_revive(id)


func _revive(id: int) -> void:
	_timers.erase(id)
	var list: PackedInt32Array = waiting.duplicate()
	list.remove_at(list.find(id))
	waiting = list
	var player: NetPlayer = _player(id)
	if player == null:
		return
	var at: Variant = _above_teammate(player) if place == Place.TEAMMATE else null
	if at == null:
		at = _at_checkpoint(player)
	player.release(at)                                            # 恢復、出現在那裡（也會通知操作它的那台）
	Net.emit_everywhere(self, &"respawned", [player])


## 這台算的角色掉下去了：主機直接判，客戶端跟主機說
func _fell(player: NetPlayer) -> void:
	if Net.is_host():
		kill(player)
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_reported.get(player.peer_id, -10000)) < 500:
		return
	_reported[player.peer_id] = now
	_report_fall.rpc_id(1, player.peer_id)


## 客戶端 → 主機：我的角色掉下去了（只能說自己這台的角色）
@rpc("any_peer", "reliable")
func _report_fall(id: int) -> void:
	if not multiplayer.is_server() or absi(id) != multiplayer.get_remote_sender_id():
		return
	var player: NetPlayer = _player(id)
	if player != null:
		kill(player)


## 隊友頭上的空位（沒有就回傳 null）
func _above_teammate(player: NetPlayer) -> Variant:
	var mates: Array[NetPlayer] = []
	var partner: NetPlayer = player.get_meta(&"partner") as NetPlayer if player.has_meta(&"partner") else null
	if partner != null and is_instance_valid(partner):
		mates.append(partner)
	var others: Array[NetPlayer] = []
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node != player and node != partner:
			others.append(node as NetPlayer)
	var from: Vector2 = _died_at.get(player.peer_id, player.global_position)
	others.sort_custom(func(a: NetPlayer, b: NetPlayer) -> bool: return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	mates.append_array(others)
	for mate: NetPlayer in mates:
		if is_waiting(mate) or not _on_floor(mate):
			continue
		var height: float = drop_height
		while height >= mate.radius * 2.0 + 4.0:                  # 頭上太低就往下找，碰到天花板也不會卡進去
			var at: Vector2 = mate.global_position + Vector2(0, -height)
			if _is_free(player, at):
				return at
			height -= 16.0
	return null


## 重生旗或出生的地方（有人站著就往旁邊找空位）
func _at_checkpoint(player: NetPlayer) -> Vector2:
	var base: Vector2 = _starts.get(player.peer_id, player.global_position)
	var best: int = -1
	for node: Node in get_tree().get_nodes_in_group("checkpoints"):
		var flag: Checkpoint = node as Checkpoint
		if flag != null and flag.active and flag.order > best:
			best = flag.order
			base = flag.spawn_position()
	for step: int in 9:
		var side: float = ceili(step / 2.0) * (1.0 if step % 2 == 1 else -1.0)
		var at: Vector2 = base + Vector2(side * player.radius * 2.5, 0)
		if _is_free(player, at):
			return at
	return base


func _on_floor(player: NetPlayer) -> bool:
	var mover: Node = player.get_node_or_null("Mover")
	if mover != null and "on_floor" in mover:
		return bool(mover.get("on_floor"))
	return true


## 這個玩家放在 at 會不會卡在牆裡、別人身上
func _is_free(player: NetPlayer, at: Vector2) -> bool:
	var shape: CollisionShape2D = player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null or shape.shape == null:
		return true
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape.shape
	query.transform = Transform2D(0.0, at + shape.position)
	query.collision_mask = player.base_collision_mask() | 4
	query.exclude = [player.get_rid()]
	return player.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _player(id: int) -> NetPlayer:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if (node as NetPlayer).peer_id == id:
			return node as NetPlayer
	return null


## 每台：等復活的人藏起來
func _show_waiting() -> void:
	if not is_inside_tree():
		return
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		player.visible = not waiting.has(player.peer_id)
