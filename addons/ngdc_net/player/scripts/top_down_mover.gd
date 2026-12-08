class_name TopDownMover
extends Node
## 俯視角移動：八方向，沒有重力。放在 NetPlayer 底下，只在操作這隻角色的那台電腦算（按下去馬上動）。
## 手感有點滑是故意的（笨拙才好笑）；想要比較利落就把「加速度」調高。

## 最快多快（像素／秒）
@export_range(20, 1000, 10, "suffix:px/s") var speed: float = 240.0
## 加速度：越大起步、轉彎越快
@export_range(100, 10000, 50) var acceleration: float = 1400.0
## 沒按方向時停下來的速度
@export_range(100, 10000, 50) var friction: float = 1000.0

@onready var _body: RigidBody2D = get_parent() as RigidBody2D
@onready var _input: PlayerInput = _body.get_node_or_null("PlayerInput") as PlayerInput


func _ready() -> void:
	_body.gravity_scale = 0.0


func _physics_process(delta: float) -> void:
	if not NetPlayer.moves_here(_body) or _input == null:
		return
	var target: Vector2 = _input.move * speed
	var rate: float = acceleration if _input.move != Vector2.ZERO else friction
	_body.linear_velocity = _body.linear_velocity.move_toward(target, rate * delta)
