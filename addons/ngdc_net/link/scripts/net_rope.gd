class_name NetRope
extends Node2D
## 繩子：綁住兩端，超過長度才拉（像繩子，不像棍子）。
##
## 兩端可以指到關卡裡的任何 Node2D（箱子、牆上的點），或是指定第幾個玩家（照大廳順序，含 2P 與假人）；
## 兩格都留空的那一端就是「釘子」，固定在繩子節點自己的位置。
## 同步原則：每台只拉自己算的那一端（玩家在操作它的電腦算，箱子在主機算），兩邊用同一個公式就不會打架。
## 鬆的時候會畫成往下垂的曲線，拉緊時畫直線並偏紅。

@export_group("兩端")
## A 端綁哪個節點（箱子、任何 Node2D）。A 端玩家不是 0 時不看這裡；兩個都沒填＝釘在繩子自己的位置
@export var a_path: NodePath = NodePath("")
## A 端綁第幾個玩家（1＝第 1 個玩家，0＝改看 A 端節點）
@export_range(0, 16, 1) var a_player: int = 0
## B 端綁哪個節點（箱子、任何 Node2D）。B 端玩家不是 0 時不看這裡；兩個都沒填＝釘在繩子自己的位置
@export var b_path: NodePath = NodePath("")
## B 端綁第幾個玩家（1＝第 1 個玩家，0＝改看 B 端節點）
@export_range(0, 16, 1) var b_player: int = 0

@export_group("物理")
## 要不要啟用（主機改了每台都會同步，例如剪斷繩子）
@export var enabled: bool = true:
	set(value):
		enabled = value
		queue_redraw()
## 繩子長度（像素）：兩端超過這個距離才會拉
@export_range(32.0, 800.0, 8.0, "suffix:px") var length: float = 160.0:
	set(value):
		length = value
		queue_redraw()
## 拉的力道（越大越不容易被拉長）
@export_range(1.0, 60.0, 1.0) var stiffness: float = 18.0

@export_group("外觀")
## 繩子顏色（拉緊時會往紅偏）
@export var color: Color = Color(0.85, 0.78, 0.62)
## 線的粗細（像素）
@export_range(1.0, 16.0, 0.5, "suffix:px") var width: float = 3.0

## 鬆的時候最多往下垂幾像素
const MAX_SAG: float = 40.0
## 曲線分段數
const CURVE_SEGMENTS: int = 14


class _End:
	var valid: bool = false
	var is_pin: bool = false
	var node: Node2D = null
	var body: RigidBody2D = null
	var position: Vector2 = Vector2.ZERO
	var draw_position: Vector2 = Vector2.ZERO
	var velocity: Vector2 = Vector2.ZERO
	var dynamic: bool = false
	var moves_here: bool = false
	var hidden_or_held: bool = false


func _init() -> void:
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["enabled", "length"]
	add_child(sync)


func _ready() -> void:
	process_physics_priority = 20
	var pin: Vector2 = global_position
	top_level = true
	global_position = pin
	z_index = 5


func _physics_process(delta: float) -> void:
	queue_redraw()
	if not enabled:
		return
	var players: Array[NetPlayer] = _sorted_players()
	var end_a: _End = _resolve_end(a_player, a_path, players)
	var end_b: _End = _resolve_end(b_player, b_path, players)
	if not end_a.valid or not end_b.valid:
		return
	if end_a.hidden_or_held or end_b.hidden_or_held:
		return
	var offset: Vector2 = end_b.position - end_a.position
	var distance: float = offset.length()
	if distance <= length or distance < 0.01:
		return
	var direction: Vector2 = offset / distance
	var pull: Vector2 = direction * (distance - length) * stiffness * delta * 10.0
	var apart: float = maxf((end_b.velocity - end_a.velocity).dot(direction), 0.0)
	var share: float = 0.5 if (end_a.dynamic and end_b.dynamic) else 1.0
	if end_a.moves_here and end_a.body != null:
		end_a.body.linear_velocity += direction * apart * share + pull
	if end_b.moves_here and end_b.body != null:
		end_b.body.linear_velocity -= direction * apart * share + pull


func _draw() -> void:
	if not enabled:
		return
	var players: Array[NetPlayer] = _sorted_players()
	var end_a: _End = _resolve_end(a_player, a_path, players)
	var end_b: _End = _resolve_end(b_player, b_path, players)
	if not end_a.valid or not end_b.valid:
		return
	if end_a.node != null and not end_a.node.visible:
		return
	if end_b.node != null and not end_b.node.visible:
		return
	var p0: Vector2 = end_a.draw_position
	var p2: Vector2 = end_b.draw_position
	var distance: float = p0.distance_to(p2)
	var tight: bool = distance >= length - 4.0
	var line_color: Color = color if not tight else color.lerp(Color(1.0, 0.5, 0.4), 0.6)
	if tight:
		draw_line(to_local(p0), to_local(p2), line_color, width, true)
	else:
		var slack: float = clampf((length - distance) / maxf(length, 1.0), 0.0, 1.0)
		var sag: float = slack * MAX_SAG
		var control: Vector2 = (p0 + p2) * 0.5 + Vector2.DOWN * (sag * 2.0)
		var points: PackedVector2Array = PackedVector2Array()
		points.resize(CURVE_SEGMENTS + 1)
		for i: int in range(CURVE_SEGMENTS + 1):
			var t: float = float(i) / float(CURVE_SEGMENTS)
			var omt: float = 1.0 - t
			var world_pt: Vector2 = omt * omt * p0 + 2.0 * omt * t * control + t * t * p2
			points[i] = to_local(world_pt)
		draw_polyline(points, line_color, width, true)
	if end_a.is_pin or end_b.is_pin:
		draw_circle(Vector2.ZERO, width + 2.0, color.darkened(0.35))


## 共用拉力公式：把一個在這台計算的剛體拉向 anchor（超過 max_length 才拉）
static func pull_body(
	body: RigidBody2D,
	anchor: Vector2,
	anchor_velocity: Vector2,
	max_length: float,
	rope_stiffness: float,
	delta: float,
	split: bool = false
) -> void:
	var offset: Vector2 = anchor - body.global_position
	var distance: float = offset.length()
	if distance <= max_length or distance < 0.01:
		return
	var direction: Vector2 = offset / distance
	var pull: Vector2 = direction * (distance - max_length) * rope_stiffness * delta * 10.0
	var body_vel: Vector2 = (body as NetPlayer).moving_velocity() if body is NetPlayer else body.linear_velocity
	var apart: float = maxf((anchor_velocity - body_vel).dot(direction), 0.0)
	var share: float = 0.5 if split else 1.0
	body.linear_velocity += direction * apart * share + pull


func _resolve_end(player_index: int, path: NodePath, players: Array[NetPlayer]) -> _End:
	var end: _End = _End.new()
	if player_index > 0:
		if player_index > players.size():
			return end
		_fill_player(end, players[player_index - 1])
		return end
	if not path.is_empty():
		var target: Node2D = get_node_or_null(path) as Node2D
		if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
			return end
		if target is NetPlayer:
			_fill_player(end, target as NetPlayer)
			return end
		if target is Carryable:
			var item: Carryable = target as Carryable
			var holder: NetPlayer = item.carrier()
			if holder != null:
				_fill_player(end, holder)
				end.position = holder.global_position + item.carry_offset
				end.draw_position = item.visual_position()
				return end
		end.valid = true
		end.node = target
		end.position = target.global_position
		end.draw_position = (target as Carryable).visual_position() if target is Carryable else target.global_position
		if target is RigidBody2D:
			var rb: RigidBody2D = target as RigidBody2D
			end.body = rb
			end.moves_here = Net.is_host() and not rb.freeze
			end.dynamic = (not rb.freeze) if Net.is_host() else _has_position_sync(rb)
			end.velocity = rb.linear_velocity if end.moves_here else _synced_velocity(rb)
		return end
	end.valid = true
	end.is_pin = true
	end.position = global_position
	end.draw_position = global_position
	return end


static func _fill_player(end: _End, player: NetPlayer) -> void:
	end.valid = true
	end.node = player
	end.body = player
	end.position = player.global_position
	end.draw_position = player.global_position
	end.velocity = player.moving_velocity()
	end.dynamic = true
	end.moves_here = player.is_simulated()
	end.hidden_or_held = not player.visible or player.is_held()


func _sorted_players() -> Array[NetPlayer]:
	var players: Array[NetPlayer] = []
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player != null and is_instance_valid(player) and not player.is_queued_for_deletion():
			players.append(player)
	var order: Array[int] = Net.game_player_ids()
	players.sort_custom(func(a: NetPlayer, b: NetPlayer) -> bool: return _rank(order, a.peer_id) < _rank(order, b.peer_id))
	return players


static func _rank(order: Array[int], id: int) -> int:
	var at: int = order.find(id)
	return at if at >= 0 else 10000 + absi(id)


static func _synced_velocity(node: Node) -> Vector2:
	for child: Node in node.get_children():
		if child is NetSync:
			return (child as NetSync).velocity()
	return Vector2.ZERO


static func _has_position_sync(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is NetSync and (child as NetSync).every_frame.has("position"):
			return true
	return false
