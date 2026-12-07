class_name NetPlayer
extends RigidBody2D
## 連線玩家：一個圓形的 RigidBody2D，顏色和名字照大廳分配。物理只在主機算，客戶端只顯示結果。
##
## 底下要有：PlayerInput（輸入）、一個移動（TopDownMover 或 PlatformMover）、NetSync（同步位置和 role）。
## 現成的：addons/ngdc_net/player/top_down_player.tscn、platform_player.tscn，複製一份改顏色、大小就好。
##
## 常用的：
##   player.peer_id           是哪個玩家的（同一台電腦的 2P 是負的：-自己的編號）
##   player.is_me()           是不是這台電腦在操作的（鏡頭、HUD、只有自己才震畫面，用這個判斷；2P 也算）
##   player.role              角色／隊伍，主機設定（例如 "鬼"），每台都會同步、發 role_changed
##   player.input             PlayerInput
## 所有玩家都在 group「players」；這台電腦的（我和 2P）另外在「local_player」。
## 鏡頭的跟隨群組填「local_view」：PlayerSpawner 放的點，跟著這台電腦的玩家（有 2P 時在兩個人中間）。

## 角色／隊伍變了（每台都會收到）
signal role_changed(role: String)

@export_group("外觀")
## 圓的半徑（像素）。碰撞範圍也跟著變
@export_range(6, 64, 1, "suffix:px") var radius: float = 18.0
## 顯示名字
@export var show_name: bool = true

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


func _enter_tree() -> void:
	var text: String = String(name)
	peer_id = text.substr(6).to_int() if text.begins_with("Player") and text.substr(6).is_valid_int() else 1
	add_to_group("players")
	if is_me():
		add_to_group("local_player")


func _ready() -> void:
	lock_rotation = true
	can_sleep = false
	color = Net.player_color(peer_id)
	var shape: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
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


## 主機用：瞬間移動到 at（全域座標），速度歸零。重生、傳送用這個，
## 不要直接改 position（RigidBody2D 的位置由物理引擎管，直接改下一幀可能會被蓋回去）
func teleport(at: Vector2) -> void:
	global_position = at
	linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, at))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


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
