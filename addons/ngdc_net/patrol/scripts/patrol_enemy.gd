@tool
class_name PatrolEnemy
extends CharacterBody2D
## 巡邏怪（平台遊戲用）：左右走，撞到牆或走到平台邊緣就回頭；碰到玩家發 touched_player。
## 主機算，每台同步。俯視角的遊戲不適用（它會往下掉）。
##
## 用法：拖 patrol_enemy.tscn 放在平台上；touched_player 連到 Respawner 的 kill（碰到就死）
## 或自己的方法（扣血、加分……）。玩家穿得過它，不會被它推。

## 碰到玩家（每台都會收到；同一個人要隔「碰到之後幾秒」才會再算一次）
signal touched_player(player: NetPlayer)

@export_group("走路")
## 走多快（像素／秒）
@export_range(10, 600, 5, "suffix:px/s") var speed: float = 80.0
## 一開始往哪走
@export_enum("往左", "往右") var start_direction: int = 1
## 走到平台邊緣就回頭（關掉＝會走下去）
@export var turn_at_ledge: bool = true
## 重力倍率（專案預設重力 980 × 這個）
@export_range(0.0, 5.0, 0.1) var gravity: float = 1.6

@export_group("碰到玩家")
## 同一個人碰到之後幾秒內不再算
@export_range(0.0, 5.0, 0.1, "suffix:秒") var hit_cooldown: float = 1.0

@export_group("外觀")
## 大小（像素）
@export var size: Vector2 = Vector2(32, 32):
	set(value):
		size = value
		_rebuild()
## 顏色
@export var color: Color = Color(0.9, 0.3, 0.3)

## 面向：1＝右、-1＝左（主機改，每台同步）
var facing: int = 1:
	set(value):
		facing = value
		queue_redraw()

var _shape: CollisionShape2D
var _hitbox: Area2D
var _hit_shape: CollisionShape2D
## 主機：編號 → 還要幾秒才能再碰
var _cooldowns: Dictionary = {}


func _init() -> void:
	collision_layer = 8                                           # 第 4 層：玩家不會撞到它（玩家只撞第 1、3 層）
	collision_mask = 1                                            # 只撞地形、牆
	if Engine.is_editor_hint():
		return
	add_to_group("enemies")
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = ["position"]
	sync.on_change = ["facing"]
	add_child(sync)


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	facing = 1 if start_direction == 1 else -1
	if Net.is_host():
		_hitbox.body_entered.connect(_on_body_entered)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape == null:
		_shape = CollisionShape2D.new()
		add_child(_shape)
		_hitbox = Area2D.new()
		_hitbox.collision_layer = 0
		_hitbox.collision_mask = 4                                # 看玩家
		_hit_shape = CollisionShape2D.new()
		_hitbox.add_child(_hit_shape)
		add_child(_hitbox)
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = size
	_shape.shape = box
	var hit: RectangleShape2D = RectangleShape2D.new()
	hit.size = size - Vector2(4, 4)                               # 小一點：擦過邊不算
	_hit_shape.shape = hit
	queue_redraw()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not Net.is_host():
		return
	for id: int in _cooldowns.keys():
		_cooldowns[id] = float(_cooldowns[id]) - delta
		if float(_cooldowns[id]) <= 0.0:
			_cooldowns.erase(id)
	if not NetRound.is_playing(self):
		return
	velocity.y += float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0)) * gravity * delta
	velocity.x = facing * speed
	move_and_slide()
	if is_on_wall() and signf(get_wall_normal().x) == -facing:
		facing = -facing                                          # 撞牆：回頭
	elif turn_at_ledge and is_on_floor() and _ledge_ahead():
		facing = -facing                                          # 前面沒地板：回頭
	_check_touching()


## 前面一個身體寬的地方，往下沒有地板
func _ledge_ahead() -> bool:
	var ahead: Transform2D = global_transform.translated(Vector2(facing * size.x, 0))
	return not test_move(ahead, Vector2(0, size.y / 2.0))


## 玩家站著不動、一直在裡面：冷卻完再算一次
func _check_touching() -> void:
	for body: Node2D in _hitbox.get_overlapping_bodies():
		_on_body_entered(body)


func _on_body_entered(body: Node2D) -> void:
	var player: NetPlayer = body as NetPlayer
	if player == null or _cooldowns.has(player.peer_id) or not NetRound.is_playing(self):
		return
	_cooldowns[player.peer_id] = hit_cooldown
	Net.emit_everywhere(self, &"touched_player", [player])


func _draw() -> void:
	var rect: Rect2 = Rect2(-size / 2.0, size)
	draw_rect(rect, color)
	draw_rect(rect, color.darkened(0.5), false, 2.0)
	var eye: Vector2 = Vector2(facing * size.x * 0.22, -size.y * 0.12)                     # 眼睛看前面
	for side: float in [-1.0, 1.0]:
		var at: Vector2 = eye + Vector2(side * size.x * 0.12, 0)
		draw_circle(at, size.x * 0.1, Color.WHITE)
		draw_circle(at + Vector2(facing * 2.0, 0), size.x * 0.05, Color.BLACK)
	draw_line(Vector2(-size.x * 0.3, size.y * 0.2), Vector2(size.x * 0.3, size.y * 0.2), Color.BLACK, 2.0)   # 嘴巴
