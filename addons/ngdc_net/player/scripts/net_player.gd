class_name NetPlayer
extends RigidBody2D
## 連線玩家：一個圓形的 RigidBody2D，顏色和名字照大廳分配。
##
## 自己的角色自己算：操作這隻角色的那台電腦算它的移動（按下去馬上動），把位置傳給大家；
## 其他台只顯示（凍結、在收到的位置之間補動畫）。主機還是裁判：誰抓到誰、分數、規則都是主機判斷。
## 主機要動別人的角色（傳送、重生）時用 teleport()、hold()、release()，會自動通知操作它的那台。
##
## 底下要有：PlayerInput（輸入）、一個移動（TopDownMover 或 PlatformMover）、NetSync（同步 role 這些主機設定的）。
## 位置不用自己同步：NetPlayer 會加一個「MoveSync」，由操作的那台傳（NetSync 填的 position 只在出生時用）。
## 玩家之間不硬撞：俯視角是「擠開」（穿過去、疊到會慢慢分開），平台是「踩頭」（Inspector「碰到別的玩家」）。
## 現成的：addons/ngdc_net/player/top_down_player.tscn、platform_player.tscn，複製一份改顏色、大小就好。
##
## 常用的：
##   player.peer_id           是哪個玩家的（同一台電腦的 2P 是負的：-自己的編號）
##   player.is_me()           是不是這台電腦在操作的（鏡頭、HUD、只有自己才震畫面，用這個判斷；2P 也算）
##   player.role              角色／隊伍，主機設定（例如 "鬼"），每台都會同步、發 role_changed
##   player.input             PlayerInput
##   player.is_simulated()    這台電腦在算它的移動嗎（自己的角色＝是；主機上的假人＝是）
## 所有玩家都在 group「players」；這台電腦的（我和 2P）另外在「local_player」。
## 鏡頭的跟隨群組填「local_view」：PlayerSpawner 放的點，跟著這台電腦的玩家（有 2P 時在兩個人中間）。

## 角色／隊伍變了（每台都會收到）
signal role_changed(role: String)

@export_group("外觀")
## 圓的半徑（像素）。碰撞範圍也跟著變
@export_range(6, 64, 1, "suffix:px") var radius: float = 18.0
## 顯示名字
@export var show_name: bool = true

@export_group("碰到別的玩家")
## 擠開：可以穿過別人，疊在一起時慢慢被推開（俯視角用）
## 踩頭：可以站在別台玩家的頭上，從側面、下面穿過去（平台用；同一台的 1P、2P 還是會互撞）
## 不做「硬撞」：連線時看到的別人是他 0.1 秒前的位置，硬撞會撞到「他剛剛在的地方」（空氣牆、被拉回去）
@export_enum("擠開", "踩頭") var touch_players: int = 0
## 疊在一起時推開的力道（0＝不推，直接穿過）
@export_range(0, 5000, 50) var push_strength: float = 2000.0

## 這隻角色是哪個玩家的
var peer_id: int = 1
## 角色／隊伍（主機設定；例如 "鬼"、"紅隊"）。空字串＝沒有
var role: String = "":
	set(value):
		if role == value:
			return
		role = value
		queue_redraw()
		role_changed.emit(role)
## 顏色（預設照大廳分配；想依角色換色可以改它，只在本機生效）
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()

var _name_label: Label
## 等復活時原本的碰撞層 [layer, mask]（空的＝沒在等）
var _held_layers: Array = []


func _init() -> void:
	var sync: NetSync = NetSync.new()                             # 位置：操作的那台傳
	sync.name = "MoveSync"
	sync.every_frame = ["position"]
	sync.on_change = []
	sync.by_controller = true
	add_child(sync)


func _enter_tree() -> void:
	var text: String = String(name)
	peer_id = text.substr(6).to_int() if text.begins_with("Player") and text.substr(6).is_valid_int() else 1
	add_to_group("players")
	if is_me():
		add_to_group("local_player")
	for child: Node in get_children():
		var sync: NetSync = child as NetSync
		if sync == null:
			continue
		if sync.by_controller:
			sync.set_multiplayer_authority(controller_id())
		elif sync.every_frame.has("position"):                  # 主機的同步：位置只在出生時傳，之後由 MoveSync 傳
			var list: PackedStringArray = sync.every_frame.duplicate()
			list.remove_at(list.find("position"))
			sync.every_frame = list
			sync.spawn_only = ["position"]


func _ready() -> void:
	lock_rotation = true
	can_sleep = false
	color = Net.player_color(peer_id)
	if not is_simulated():                                        # 別台的角色：沒有摩擦力、不反彈，碰到時不會把這台的角色拖著走、彈開
		var material: PhysicsMaterial = PhysicsMaterial.new()
		material.friction = 0.0
		material.bounce = 0.0
		physics_material_override = material
	if touch_players == 0:
		collision_mask &= ~4                                          # 擠開：不跟玩家那一層（第 3 層）硬撞
	var shape: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null and touch_players == 1 and not is_simulated():
		shape.one_way_collision = true                                # 踩頭：別台的角色只有頭頂是硬的
	if shape != null and shape.shape is CircleShape2D:
		shape.shape = shape.shape.duplicate()
		(shape.shape as CircleShape2D).radius = radius
	if show_name:
		_name_label = Label.new()
		_name_label.text = Net.player_name(peer_id)
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_label.size = Vector2(160, 22)
		_name_label.position = Vector2(-80, -radius - 26)
		_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_name_label.add_theme_constant_override("outline_size", 4)
		add_child(_name_label)


## 是不是這台電腦在操作的（我自己，或同一台的 2P）
func is_me() -> bool:
	return Net.is_local(peer_id)


## 是不是同一台電腦的第二個人（2P）
func is_guest() -> bool:
	return peer_id < 0


## 操作這隻角色的是哪台電腦（2P 跟 1P 同一台；單機的假人是主機）
func controller_id() -> int:
	return 1 if Net.is_dummy(peer_id) else absi(peer_id)


## 這台電腦在算它的移動嗎（是＝這台的移動、彈跳墊、傳送門會動它；不是＝只顯示收到的位置）
func is_simulated() -> bool:
	return controller_id() == Net.my_id()


## 這個東西在這台算移動嗎（玩家看 is_simulated()，其他東西（箱子）在主機算）
static func moves_here(body: Node) -> bool:
	return (body as NetPlayer).is_simulated() if body is NetPlayer else Net.is_host()


## 現在的速度（別台的角色用收到的位置算；跟著別人走、畫殘影用）
func moving_velocity() -> Vector2:
	if is_simulated():
		return linear_velocity
	var sync: NetSync = get_node_or_null("MoveSync") as NetSync
	return sync.velocity() if sync != null else Vector2.ZERO


## 瞬間移動到 at（全域座標），速度歸零。重生、傳送用這個，
## 不要直接改 position（RigidBody2D 的位置由物理引擎管，直接改下一幀可能會被蓋回去）。
## 主機動別人的角色：會通知操作它的那台
func teleport(at: Vector2) -> void:
	_teleport_here(at)
	if not is_simulated() and Net.is_online() and Net.is_host():
		_teleport_remote.rpc_id(controller_id(), at)


## 主機用：停住、碰不到東西（等復活）。會通知操作它的那台
func hold() -> void:
	_hold_here()
	if not is_simulated() and Net.is_online() and Net.is_host():
		_hold_remote.rpc_id(controller_id())


## 主機用：恢復（復活），出現在 at。會通知操作它的那台
func release(at: Vector2) -> void:
	_release_here(at)
	if not is_simulated() and Net.is_online() and Net.is_host():
		_release_remote.rpc_id(controller_id(), at)


## 正在等復活（hold() 了）
func is_held() -> bool:
	return not _held_layers.is_empty()


## 原本會撞到哪些層（等復活時碰撞層是 0，這裡回傳原本的）
func base_collision_mask() -> int:
	return int(_held_layers[1]) if is_held() else collision_mask


## 擠開：跟別的玩家疊在一起時，只推自己（每台推自己的角色，兩台不會打架）。
## 用加速度推，牆還是擋得住，不會把人擠穿牆
func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if push_strength <= 0.0 or collision_layer == 0:
		return
	var push: Vector2 = Vector2.ZERO
	for node: Node in get_tree().get_nodes_in_group("players"):
		var other: NetPlayer = node as NetPlayer
		if other == null or other == self or other.collision_layer == 0:
			continue
		if touch_players == 1 and other.is_simulated():               # 踩頭：同一台的 1P、2P 本來就會互撞
			continue
		var offset: Vector2 = state.transform.origin - other.global_position
		var reach: float = radius + other.radius
		var distance: float = offset.length()
		if distance >= reach:
			continue
		var away: Vector2 = offset / distance if distance > 0.5 else Vector2.RIGHT.rotated(float(peer_id))   # 完全疊在一起：照編號挑個方向
		push += away * (1.0 - distance / reach)
	if touch_players == 1:
		push.y = 0.0                                                  # 平台：只往左右推，不影響跳和踩頭
	state.linear_velocity += push * push_strength * state.step


func _teleport_here(at: Vector2) -> void:
	global_position = at
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, at))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
	reset_physics_interpolation()                                 # 直接出現在那裡，不要從原本的地方滑過去
	var sync: NetSync = get_node_or_null("MoveSync") as NetSync
	if sync != null and not is_simulated():
		sync.hold(position)                                       # 傳送前送出、晚到的舊位置不要


func _hold_here() -> void:
	if is_held():
		return
	_held_layers = [collision_layer, collision_mask]
	set_deferred(&"collision_layer", 0)                           # 用 deferred：可能是在碰撞的訊號裡呼叫的
	set_deferred(&"collision_mask", 0)
	if is_simulated():
		set_deferred(&"freeze", true)


func _release_here(at: Vector2) -> void:
	if is_held():
		collision_layer = int(_held_layers[0])
		collision_mask = int(_held_layers[1])
		_held_layers.clear()
	if is_simulated():
		freeze = false
	_teleport_here(at)


@rpc("authority", "call_remote", "reliable")
func _teleport_remote(at: Vector2) -> void:
	_teleport_here(at)


@rpc("authority", "call_remote", "reliable")
func _hold_remote() -> void:
	_hold_here()


@rpc("authority", "call_remote", "reliable")
func _release_remote(at: Vector2) -> void:
	_release_here(at)


## 輸入（底下的 PlayerInput）
var input: PlayerInput:
	get:
		if _input == null:
			for child: Node in get_children():
				if child is PlayerInput:
					_input = child
		return _input
var _input: PlayerInput


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color.WHITE if is_me() else color.darkened(0.5), 3.0 if is_me() else 2.0)
	draw_circle(Vector2(radius * 0.35, -radius * 0.2), radius * 0.15, Color.BLACK)     # 眼睛
	draw_circle(Vector2(-radius * 0.15, -radius * 0.2), radius * 0.15, Color.BLACK)
