class_name PlatformMover
extends Node
## 平台移動：左右＋跳＋地面判斷。放在 NetPlayer 底下，只在操作這隻角色的那台電腦算（按下去馬上動）。
## 地面判斷（on_floor）每台都算（主機的重生要知道誰站在地上）。
## 跳躍鍵在 PlayerInput 設（預設 W／↑／空白）。手感的數字都在下面，組員只改數字。

signal jumped()
signal landed()

@export_group("左右")
## 最快多快（像素／秒）
@export_range(20, 1000, 10, "suffix:px/s") var speed: float = 260.0
## 地上的加速度
@export_range(100, 10000, 50) var acceleration: float = 2200.0
## 空中的加速度（小一點，比較難在空中轉向）
@export_range(100, 10000, 50) var air_acceleration: float = 1200.0

@export_group("跳")
## 起跳速度（越大跳越高）
@export_range(100, 2000, 10, "suffix:px/s") var jump_speed: float = 640.0
## 重力倍率（專案預設重力 980 × 這個）
@export_range(0.1, 5.0, 0.1) var gravity: float = 1.6
## 離開平台後還能跳的時間（土狼時間）
@export_range(0.0, 0.5, 0.01, "suffix:秒") var coyote_time: float = 0.1
## 落地前多久按跳也算（跳躍緩衝）
@export_range(0.0, 0.5, 0.01, "suffix:秒") var jump_buffer: float = 0.12

## 現在站在地上嗎
var on_floor: bool = false
## 腳下踩的東西（地板、別的玩家、箱子；沒踩東西＝null）
var standing_on: Object = null

## 頭上的人離我多近算「站在我頭上」（兩個人碰在一起的距離再多幾像素）
const HEAD_GAP: float = 6.0

var _coyote: float = 0.0
var _buffer: float = 0.0

@onready var _body: RigidBody2D = get_parent() as RigidBody2D
@onready var _input: PlayerInput = _body.get_node_or_null("PlayerInput") as PlayerInput


func _ready() -> void:
	_body.gravity_scale = gravity


func _physics_process(delta: float) -> void:
	var was_on_floor: bool = on_floor
	_find_floor()
	if not NetPlayer.moves_here(_body) or _input == null:
		return
	if on_floor and not was_on_floor:
		landed.emit()
	_coyote = coyote_time if on_floor else _coyote - delta
	_buffer = jump_buffer if _input.jump_pressed() else _buffer - delta
	var velocity: Vector2 = _body.linear_velocity
	var rate: float = acceleration if on_floor else air_acceleration
	var carry: float = _ground_speed()                                     # 踩在會動的東西上（別人頭上）：跟著走
	velocity.x = move_toward(velocity.x - carry, _input.move.x * speed, rate * delta) + carry
	if _buffer > 0.0 and _coyote > 0.0 and not someone_on_head():   # 頭上有人站著：被壓住跳不起來
		velocity.y = -jump_speed
		_buffer = 0.0
		_coyote = 0.0
		jumped.emit()
	_body.linear_velocity = velocity


## 往下 2 像素會撞到東西＝站在地上。
## 撞到的面要朝上才算腳下：疊羅漢時頭上的人跟我貼著，有時候會先撞到他（面朝下），
## 那就先忽略他再找一次，不然會以為自己「踩在頭上的人身上」
func _find_floor() -> void:
	on_floor = false
	standing_on = null
	var skipped: Array[PhysicsBody2D] = []
	for i: int in 3:
		var hit: KinematicCollision2D = KinematicCollision2D.new()
		if not _body.test_move(_body.global_transform, Vector2(0, 2), hit):
			break
		if hit.get_normal().y < -0.3:                                # 朝上的面（地板、箱子頂、別人的頭）
			on_floor = true
			standing_on = hit.get_collider()
			break
		var other: PhysicsBody2D = hit.get_collider() as PhysicsBody2D
		if other == null:
			break
		_body.add_collision_exception_with(other)
		skipped.append(other)
	for other: PhysicsBody2D in skipped:
		_body.remove_collision_exception_with(other)


## 有沒有別的玩家站在我頭上（左右對齊、高度剛好貼著）。
## 有的話跳不起來：連線時別台的角色只有頭頂是硬的，下面的人一跳會穿過去、落在他頭上又能跳，
## 兩台互相把對方往上推就會一直往上跳；同一台的 1P、2P 也照這個規則，比較好懂
func someone_on_head() -> bool:
	var me: NetPlayer = _body as NetPlayer
	if me == null:
		return false
	for node: Node in me.get_tree().get_nodes_in_group("players"):
		var other: NetPlayer = node as NetPlayer
		if other == null or other == me or other.collision_layer == 0 or not other.visible:
			continue
		var reach: float = me.radius + other.radius
		var above: float = me.global_position.y - other.global_position.y   # 正的＝對方在上面
		if absf(me.global_position.x - other.global_position.x) < reach * 0.8 and above > reach * 0.5 and above < reach + HEAD_GAP:
			return true
	return false


## 腳下的東西往左右走多快（踩在別人頭上時跟著走）
func _ground_speed() -> float:
	if standing_on is NetPlayer:
		return (standing_on as NetPlayer).moving_velocity().x       # 別台的角色：用收到的位置算速度
	var body: RigidBody2D = standing_on as RigidBody2D
	return body.linear_velocity.x if body != null and not body.freeze else 0.0
