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

var _coyote: float = 0.0
var _buffer: float = 0.0

@onready var _body: RigidBody2D = get_parent() as RigidBody2D
@onready var _input: PlayerInput = _body.get_node_or_null("PlayerInput") as PlayerInput


func _ready() -> void:
	_body.gravity_scale = gravity


func _physics_process(delta: float) -> void:
	var was_on_floor: bool = on_floor
	var hit: KinematicCollision2D = KinematicCollision2D.new()
	on_floor = _body.test_move(_body.global_transform, Vector2(0, 2), hit)   # 往下 2 像素會撞到東西＝站在地上
	standing_on = hit.get_collider() if on_floor else null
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
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = -jump_speed
		_buffer = 0.0
		_coyote = 0.0
		jumped.emit()
	_body.linear_velocity = velocity


## 腳下的東西往左右走多快（踩在別人頭上時跟著走）
func _ground_speed() -> float:
	if standing_on is NetPlayer:
		return (standing_on as NetPlayer).moving_velocity().x       # 別台的角色：用收到的位置算速度
	var body: RigidBody2D = standing_on as RigidBody2D
	return body.linear_velocity.x if body != null and not body.freeze else 0.0
