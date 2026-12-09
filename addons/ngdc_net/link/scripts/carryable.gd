class_name Carryable
extends RigidBody2D
## 搬運與一起抬：靠近按 E 拿起來或抓住；再按 E 放下或放手。
##
## 一個積木兩種用法，看「需要幾個人」（players_needed）：
##   1（搬運）：一個人靠近按 E 舉到頭上帶著走，再按 E 往前丟出去（沒在動就原地放下）
##   2 以上（一起抬）：大家靠近各自按 E 抓住，人數不夠抬不動，人數夠了就會跟著大家走
##
## 同步原則：箱子本身在主機算（NetSync 同步位置和抓著的人）；外觀畫在子節點 Look 上，
## 搬運中直接貼在這台畫面上的搬運者頭上，不會慢半拍。

## 搬起來了，或一起抬的人數剛好湊齊（每台都會收到）。by 是抓著的玩家編號
signal picked_up(by: Array)
## 放下了，或一起抬的人數變得不夠（每台都會收到）
signal dropped()

@export_group("搬運")
## 平台關卡（有重力）：勾了箱子會掉下來，搬起來、一起抬都舉在頭上
@export var side_view: bool = false
## 要幾個人才抬得動（1＝單人搬運，2 以上＝大家一起抬）
@export_range(1, 8, 1) var players_needed: int = 1
## 搬著或抓著的時候，玩家移動速度變成原本的幾倍
@export_range(0.1, 1.0, 0.05) var slow: float = 0.7
## 放下時往移動方向丟出去多快（0＝原地放下）
@export_range(0.0, 1000.0, 10.0, "suffix:px/s") var throw_speed: float = 300.0
## 離箱子邊緣多近可以抓（像素）
@export_range(8.0, 200.0, 4.0, "suffix:px") var grab_range: float = 40.0
## 一個人搬時放在頭上哪裡（相對搬運者的偏移）
@export var carry_offset: Vector2 = Vector2(0.0, -44.0)

@export_group("外觀")
## 箱子大小（像素；自動產生碰撞形狀和外觀）
@export var size: Vector2 = Vector2(48.0, 48.0):
	set(value):
		size = value
		_update_visual_layout()
## 顏色
@export var color: Color = Color(0.68, 0.48, 0.3):
	set(value):
		color = value
		if _look != null:
			_look.queue_redraw()
## 箱子上的字（例如「沙發」）
@export var label: String = "":
	set(value):
		label = value
		if _title_label != null:
			_title_label.text = label

## 現在抓著這個箱子的玩家編號（主機改，每台同步）
var holders: PackedInt32Array = PackedInt32Array():
	set(value):
		holders = value
		_apply_collision_state()
		if _look != null:
			_look.queue_redraw()
## 每個人抓的位置（相對箱子中心，抓的那一刻算；主機改，每台同步）
var grips: PackedVector2Array = PackedVector2Array()

## 平台模式的重力倍率（與 PlatformMover.gravity 預設值 1.6 一致）
const SIDE_GRAVITY: float = 1.6
## 一起抬時拉住玩家的鬆度（像素）
const GRIP_SLACK: float = 12.0
## 一起抬時拉住玩家的力道
const GRIP_STIFFNESS: float = 18.0

var _base_layer: int = 1
var _base_mask: int = 5
var _was_active: bool = false
var _prev_interact: Dictionary = {}
var _facing: Dictionary = {}
var _auto_shape: RectangleShape2D
var _look: Node2D
var _title_label: Label
var _prompt_label: Label


func _init() -> void:
	collision_layer = 1
	collision_mask = 5
	gravity_scale = 0.0
	lock_rotation = true
	can_sleep = false
	linear_damp = 4.0
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = ["position", "rotation"]
	sync.on_change = ["holders", "grips"]
	add_child(sync)


func _enter_tree() -> void:
	add_to_group("carryables")


func _ready() -> void:
	process_physics_priority = 10                                 # 排在 PlayerInput 和 Mover 之後，才能正確限速與拉住玩家
	_base_layer = collision_layer
	_base_mask = collision_mask
	if side_view:
		gravity_scale = SIDE_GRAVITY
		linear_damp = 0.0
		if physics_material_override == null:
			var mat: PhysicsMaterial = PhysicsMaterial.new()
			mat.friction = 1.0
			mat.bounce = 0.0
			physics_material_override = mat
	if players_needed >= 2 and is_equal_approx(mass, 1.0):
		mass = 20.0                                               # 需要多人抬的東西沒抬起時比較重，不容易一個人撞飛
		if not side_view:
			linear_damp = maxf(linear_damp, 8.0)
	_ensure_collision_shape()
	_ensure_look()
	_apply_collision_state()
	_sync_look_transform()


## 這個玩家現在正搬著／抓著哪個東西（沒有就回傳 null）
static func held_by(player: NetPlayer) -> Carryable:
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return null
	for node: Node in player.get_tree().get_nodes_in_group("carryables"):
		var item: Carryable = node as Carryable
		if item != null and item.has_holder(player.peer_id):
			return item
	return null


## 這個編號的玩家有沒有抓著我
func has_holder(peer_id: int) -> bool:
	return holders.find(peer_id) >= 0


## 正在單人搬運嗎
func is_carried() -> bool:
	return players_needed == 1 and not holders.is_empty()


## 正在多人一起抬（人數已經夠了）嗎
func is_lifted() -> bool:
	return players_needed >= 2 and holders.size() >= players_needed


## 正在單人搬運我的人（沒有就回傳 null）
func carrier() -> NetPlayer:
	if not is_carried():
		return null
	return _find_player(holders[0])


## 畫面上實際顯示的位置（搬運中是搬運者頭上，平常是箱子本體）
func visual_position() -> Vector2:
	if _look != null:
		return _look.global_position
	var c: NetPlayer = carrier()
	return c.global_position + carry_offset if c != null else global_position


func _process(_delta: float) -> void:
	_sync_look_transform()


func _physics_process(delta: float) -> void:
	if Net.is_host():
		_host_prune_holders()
		_host_update_facing()
		_host_handle_interact()
		if is_carried():
			_host_follow_carrier()
	_limit_holder_speeds()
	if Net.is_host() and is_lifted():
		if side_view:
			_host_follow_lifted()
		else:
			_host_move_lifted()
	if players_needed >= 2 and not holders.is_empty():
		_tether_holders(delta)
		if _look != null:
			_look.queue_redraw()
	_sync_look_transform()
	_update_prompt()


func _ensure_collision_shape() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return
	var shape: CollisionShape2D = CollisionShape2D.new()
	shape.name = "CollisionShape2D"
	_auto_shape = RectangleShape2D.new()
	_auto_shape.size = size
	shape.shape = _auto_shape
	add_child(shape)


func _ensure_look() -> void:
	_look = get_node_or_null("Look") as Node2D
	if _look == null:
		_look = Node2D.new()
		_look.name = "Look"
		add_child(_look)
	_look.top_level = true
	_look.z_index = 1
	if not _look.draw.is_connected(_draw_look):
		_look.draw.connect(_draw_look)
	_title_label = NetLabel.make(_look, Vector2(-maxf(size.x, 120.0) * 0.5, -13.0), maxf(size.x, 120.0))
	_title_label.text = label
	_prompt_label = NetLabel.make(_look, Vector2(-160.0, -size.y * 0.5 - 30.0), 320.0)
	_prompt_label.text = ""
	_look.queue_redraw()


func _update_visual_layout() -> void:
	if _auto_shape != null:
		_auto_shape.size = size
	if _title_label != null:
		var w: float = maxf(size.x, 120.0)
		_title_label.position = Vector2(-w * 0.5, -13.0)
		_title_label.size = Vector2(w, 26.0)
	if _prompt_label != null:
		_prompt_label.position = Vector2(-160.0, -size.y * 0.5 - 30.0)
	if _look != null:
		_look.queue_redraw()


func _draw_look() -> void:
	var rect: Rect2 = Rect2(-size * 0.5, size)
	var fill: Color = color.lightened(0.08) if (is_carried() or is_lifted()) else color
	_look.draw_rect(rect, fill)
	_look.draw_rect(rect, color.darkened(0.4), false, 3.0)
	if size.x >= 28.0 and size.y >= 28.0:
		var inset: Rect2 = rect.grow(-6.0)
		_look.draw_rect(inset, color.darkened(0.18), false, 1.5)
	if players_needed >= 2 and not holders.is_empty():
		var half: Vector2 = size * 0.5
		for i: int in range(holders.size()):
			var player: NetPlayer = _find_player(holders[i])
			if player == null:
				continue
			var grip: Vector2 = grips[i] if i < grips.size() else Vector2.ZERO
			var edge_pt: Vector2 = grip.clamp(-half, half)
			var player_local: Vector2 = _look.to_local(player.global_position)
			_look.draw_line(edge_pt, player_local, player.color, 3.0, true)
			_look.draw_circle(edge_pt, 4.0, player.color)


func _sync_look_transform() -> void:
	if _look == null:
		return
	var c: NetPlayer = carrier()
	if c != null:
		_look.global_position = c.global_position + carry_offset
		_look.rotation = 0.0
		_look.z_index = 4
	elif side_view and is_lifted():
		_look.global_position = _holders_center() + carry_offset
		_look.rotation = 0.0
		_look.z_index = 4
	else:
		_look.global_position = global_position
		_look.rotation = rotation
		_look.z_index = 1


func _apply_collision_state() -> void:
	if not is_inside_tree():
		return
	if is_carried() or (side_view and is_lifted()):
		collision_layer = 0
		collision_mask = 0
		if Net.is_host():
			freeze = true
	elif is_lifted():
		collision_layer = 0
		collision_mask = 1
		if Net.is_host():
			freeze = false
	else:
		collision_layer = _base_layer
		collision_mask = _base_mask
		if Net.is_host():
			freeze = false


func _host_prune_holders() -> void:
	if holders.is_empty():
		return
	var kept_holders: PackedInt32Array = PackedInt32Array()
	var kept_grips: PackedVector2Array = PackedVector2Array()
	var removed_ids: Array[int] = []
	var dropped_carrier: NetPlayer = null
	var was_carried: bool = is_carried()
	var was_lifted: bool = is_lifted()
	var changed: bool = false
	for i: int in range(holders.size()):
		var id: int = holders[i]
		var player: NetPlayer = _find_player(id)
		if player == null or player.is_held() or not player.visible:
			changed = true
			removed_ids.append(id)
			if was_carried and i == 0:
				dropped_carrier = player
			continue
		kept_holders.append(id)
		kept_grips.append(grips[i] if i < grips.size() else Vector2.ZERO)
	if not changed:
		return
	var was_active: bool = _was_active
	grips = kept_grips
	holders = kept_holders
	if was_carried and not is_carried():
		_host_finish_single_drop(dropped_carrier, false)
	elif was_lifted and not is_lifted():
		_host_stop_lifted()
	for removed_id: int in removed_ids:
		_facing.erase(removed_id)
	_host_check_active_signals(was_active)


func _host_update_facing() -> void:
	if not side_view or holders.is_empty():
		return
	for id: int in holders:
		var player: NetPlayer = _find_player(id)
		if player != null and player.input != null and absf(player.input.move.x) > 0.01:
			_facing[id] = -1.0 if player.input.move.x < 0.0 else 1.0


func _host_handle_interact() -> void:
	var playing: bool = NetRound.is_playing(self)
	var seen: Dictionary = {}
	var frame: int = Engine.get_physics_frames()
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player == null or not is_instance_valid(player):
			continue
		seen[player.peer_id] = true
		var held_now: bool = playing and player.input != null and player.input.interact_held
		var was_held: bool = bool(_prev_interact.get(player.peer_id, false))
		_prev_interact[player.peer_id] = held_now
		if not playing or not held_now or was_held:
			continue
		if player.is_held() or not player.visible:
			continue
		if int(player.get_meta(&"_carry_acted_frame", -1)) == frame:
			continue
		if has_holder(player.peer_id):
			player.set_meta(&"_carry_acted_frame", frame)
			_host_release_player(player)
		elif _can_grab(player):
			player.set_meta(&"_carry_acted_frame", frame)
			_host_grab_player(player)
	for id: Variant in _prev_interact.keys():
		if not seen.has(id):
			_prev_interact.erase(id)


func _can_grab(player: NetPlayer) -> bool:
	if Carryable.held_by(player) != null:
		return false
	if players_needed == 1 and not holders.is_empty():
		return false
	return _distance_to_edge(player.global_position) <= grab_range


func _host_grab_player(player: NetPlayer) -> void:
	var was_active: bool = _was_active
	var next_holders: PackedInt32Array = holders.duplicate()
	var next_grips: PackedVector2Array = grips.duplicate()
	next_holders.append(player.peer_id)
	next_grips.append((player.global_position - global_position).rotated(-rotation))
	if side_view:
		_facing[player.peer_id] = -1.0 if player.moving_velocity().x < 0.0 else 1.0
		if not was_active and next_holders.size() >= players_needed:
			var center: Vector2 = _players_center_for(next_holders)
			for i: int in range(next_holders.size()):
				var p: NetPlayer = _find_player(next_holders[i])
				if p != null:
					next_grips[i] = Vector2(p.global_position.x - center.x, next_grips[i].y)
	grips = next_grips
	holders = next_holders
	if is_carried():
		_host_follow_carrier()
	elif side_view and is_lifted():
		_host_follow_lifted()
	_host_check_active_signals(was_active)


func _host_release_player(player: NetPlayer) -> void:
	var idx: int = holders.find(player.peer_id)
	if idx < 0:
		return
	var was_active: bool = _was_active
	var was_carried: bool = is_carried()
	var was_lifted: bool = is_lifted()
	var next_holders: PackedInt32Array = holders.duplicate()
	var next_grips: PackedVector2Array = grips.duplicate()
	next_holders.remove_at(idx)
	if idx < next_grips.size():
		next_grips.remove_at(idx)
	grips = next_grips
	holders = next_holders
	if was_carried and not is_carried():
		_host_finish_single_drop(player, true)
	elif was_lifted and not is_lifted():
		_host_stop_lifted()
	_host_check_active_signals(was_active)


func _host_follow_carrier() -> void:
	var c: NetPlayer = carrier()
	if c == null:
		return
	var target_pos: Vector2 = c.global_position + carry_offset
	global_position = target_pos
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rotation, target_pos))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


func _host_follow_lifted() -> void:
	var target_pos: Vector2 = _holders_center() + carry_offset
	global_position = target_pos
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, target_pos))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


func _host_move_lifted() -> void:
	var sum: Vector2 = Vector2.ZERO
	var count: int = 0
	for id: int in holders:
		var player: NetPlayer = _find_player(id)
		if player != null:
			sum += player.moving_velocity()
			count += 1
	if count > 0:
		linear_velocity = sum / float(count)


func _host_stop_lifted() -> void:
	if side_view:
		freeze = false
		_apply_collision_state()
		linear_velocity = Vector2.ZERO
		PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rotation, global_position))
		PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
		reset_physics_interpolation()
		return
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


func _tether_holders(delta: float) -> void:
	if side_view:
		var box_vx: float = _holders_average_vx() if is_lifted() else (linear_velocity.x if Net.is_host() else _synced_velocity().x)
		for i: int in range(holders.size()):
			var player: NetPlayer = _find_player(holders[i])
			if player == null or not NetPlayer.moves_here(player):
				continue
			var grip: Vector2 = grips[i] if i < grips.size() else Vector2.ZERO
			_pull_body_x(player, global_position.x + grip.x, box_vx, GRIP_SLACK, GRIP_STIFFNESS, delta)
		return
	var box_vel: Vector2 = linear_velocity if Net.is_host() else _synced_velocity()
	for i: int in range(holders.size()):
		var player: NetPlayer = _find_player(holders[i])
		if player == null or not NetPlayer.moves_here(player):
			continue
		var grip: Vector2 = grips[i] if i < grips.size() else Vector2.ZERO
		var anchor: Vector2 = global_position + grip.rotated(rotation)
		NetRope.pull_body(player, anchor, box_vel, GRIP_SLACK, GRIP_STIFFNESS, delta, false)


func _holders_center() -> Vector2:
	return _players_center_for(holders)


func _players_center_for(ids: PackedInt32Array) -> Vector2:
	var sum: Vector2 = Vector2.ZERO
	var count: int = 0
	for id: int in ids:
		var player: NetPlayer = _find_player(id)
		if player != null:
			sum += player.global_position
			count += 1
	return sum / float(count) if count > 0 else global_position


func _holders_average_vx() -> float:
	var sum: float = 0.0
	var count: int = 0
	for id: int in holders:
		var player: NetPlayer = _find_player(id)
		if player != null:
			sum += player.moving_velocity().x
			count += 1
	return sum / float(count) if count > 0 else 0.0


static func _pull_body_x(body: RigidBody2D, anchor_x: float, anchor_vx: float, max_length: float, rope_stiffness: float, delta: float) -> void:
	var offset_x: float = anchor_x - body.global_position.x
	var distance: float = absf(offset_x)
	if distance <= max_length or distance < 0.01:
		return
	var direction_x: float = signf(offset_x)
	var pull_x: float = direction_x * (distance - max_length) * rope_stiffness * delta * 10.0
	var body_vx: float = (body as NetPlayer).moving_velocity().x if body is NetPlayer else body.linear_velocity.x
	var apart_x: float = maxf((anchor_vx - body_vx) * direction_x, 0.0)
	body.linear_velocity.x += direction_x * apart_x + pull_x


func _synced_velocity() -> Vector2:
	var sync: NetSync = get_node_or_null("Sync") as NetSync
	return sync.velocity() if sync != null else Vector2.ZERO


func _host_finish_single_drop(player: NetPlayer, allow_throw: bool) -> void:
	var drop_pos: Vector2 = global_position
	var throw_vel: Vector2 = Vector2.ZERO
	if player != null and is_instance_valid(player):
		if side_view:
			var face: float = float(_facing.get(player.peer_id, 1.0))
			_facing.erase(player.peer_id)
			var margin: float = player.radius + size.x * 0.5 + 4.0
			var lift_y: float = maxf(size.y * 0.5 - player.radius, 0.0)
			var origin: Vector2 = Vector2(player.global_position.x, player.global_position.y - lift_y)
			drop_pos = _clamp_drop_against_walls(origin, origin + Vector2(face * margin, 0.0))
			if allow_throw and absf(player.moving_velocity().x) > 5.0 and throw_speed > 0.0:
				throw_vel = Vector2(face * throw_speed, -throw_speed * 0.5)
		else:
			var dir: Vector2 = _player_move_dir(player)
			var margin: float = player.radius + maxf(size.x, size.y) * 0.5 + 4.0
			drop_pos = player.global_position + dir * margin if dir != Vector2.ZERO else player.global_position
			if dir != Vector2.ZERO:
				drop_pos = _clamp_drop_against_walls(player.global_position, drop_pos)
			if allow_throw and dir != Vector2.ZERO and throw_speed > 0.0:
				throw_vel = dir * throw_speed
	freeze = false
	_apply_collision_state()
	global_position = drop_pos
	linear_velocity = throw_vel
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rotation, drop_pos))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, throw_vel)
	reset_physics_interpolation()


func _clamp_drop_against_walls(from: Vector2, to: Vector2) -> Vector2:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, 1, [get_rid()])
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return to
	var hit_pos: Vector2 = hit["position"] as Vector2
	var back: Vector2 = (from - to).normalized()
	return hit_pos + back * (maxf(size.x, size.y) * 0.5 + 2.0)


func _host_check_active_signals(was_active: bool) -> void:
	var active_now: bool = holders.size() >= players_needed
	_was_active = active_now
	if active_now and not was_active:
		Net.emit_everywhere(self, &"picked_up", [_holders_array()])
	elif not active_now and was_active:
		Net.emit_everywhere(self, &"dropped")


func _holders_array() -> Array:
	var list: Array = []
	for id: int in holders:
		list.append(id)
	return list


func _limit_holder_speeds() -> void:
	if holders.is_empty():
		return
	for id: int in holders:
		var player: NetPlayer = _find_player(id)
		if player == null or not NetPlayer.moves_here(player):
			continue
		_limit_player_speed(player)


func _limit_player_speed(player: NetPlayer) -> void:
	var mover: Node = _find_mover(player)
	if mover == null:
		return
	var max_speed: float = float(mover.get(&"speed")) * slow
	if mover is PlatformMover:
		player.linear_velocity.x = clampf(player.linear_velocity.x, -max_speed, max_speed)
	elif player.linear_velocity.length() > max_speed:
		player.linear_velocity = player.linear_velocity.normalized() * max_speed


func _update_prompt() -> void:
	if _prompt_label == null:
		return
	var me_holding: bool = false
	var me_near: bool = false
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player == null or not player.is_me() or player.is_held() or not player.visible:
			continue
		if has_holder(player.peer_id):
			me_holding = true
		elif _can_grab(player):
			me_near = true
	if me_holding:
		_prompt_label.text = "E 放手" if players_needed == 1 else "E 放手（%d/%d 人）" % [holders.size(), players_needed]
	elif me_near:
		_prompt_label.text = "E 搬起來" if players_needed == 1 else "E 抓住（%d/%d 人）" % [holders.size(), players_needed]
	elif players_needed > 1 and not holders.is_empty():
		_prompt_label.text = "（%d/%d 人）" % [holders.size(), players_needed]
	else:
		_prompt_label.text = ""


func _distance_to_edge(world_pos: Vector2) -> float:
	var local: Vector2 = (world_pos - global_position).rotated(-rotation)
	var half: Vector2 = size * 0.5
	var dx: float = maxf(absf(local.x) - half.x, 0.0)
	var dy: float = maxf(absf(local.y) - half.y, 0.0)
	return Vector2(dx, dy).length()


func _find_player(peer_id: int) -> NetPlayer:
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player != null and is_instance_valid(player) and player.peer_id == peer_id:
			return player
	return null


static func _player_move_dir(player: NetPlayer) -> Vector2:
	var vel: Vector2 = player.moving_velocity()
	if vel.length() > 5.0:
		return vel.normalized()
	if player.input != null and player.input.move.length() > 0.1:
		return player.input.move.normalized()
	return Vector2.ZERO


static func _find_mover(player: NetPlayer) -> Node:
	for child: Node in player.get_children():
		if child is PlatformMover or child is TopDownMover:
			return child
	for child: Node in player.get_children():
		var val: Variant = child.get(&"speed")
		if val is float or val is int:
			return child
	return null
