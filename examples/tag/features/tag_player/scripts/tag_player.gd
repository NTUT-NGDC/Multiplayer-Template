class_name TagPlayer
extends NetPlayer
## 鬼抓人的玩家：一般連線玩家，多了：
##   衝刺：按動作鍵（1P 空白鍵、2P 右 Ctrl）往移動方向衝一小段，有冷卻（操作的那台算，馬上衝）；衝刺時穿過人（平常跟人是擠開），牆和門還是會擋
##   鬼：頭上兩隻紅角；拿炸彈：頭上一顆炸彈
##   出局（role＝"出局"）：變半透明幽靈，穿過人、牆、門（但飄不出場地）；只有同樣出局的人看得到
##   變慢：寒氣打到時（slow()），速度打折（操作的那台算）

@export_group("衝刺")
## 衝刺時多快（像素／秒）
@export_range(100, 2000, 10, "suffix:px/s") var dash_speed: float = 750.0
## 衝刺維持多久（秒）。距離 ≈ 速度 × 秒數
@export_range(0.05, 1.0, 0.01, "suffix:秒") var dash_time: float = 0.16
## 衝完要等幾秒才能再衝
@export_range(0.1, 10.0, 0.1, "suffix:秒") var dash_cooldown: float = 2.0

## 平常跑多快（主機的規則設定，每台同步；變慢、出局都從這個算）
var move_speed: float = 240.0:
	set(value):
		move_speed = value
		_apply_speed()
## 現在的衝刺冷卻（拿炸彈的人比較短；主機設定，每台同步，畫冷卻條用）
var dash_cd: float = 2.0
## 衝了幾次（操作的那台加，每台同步；變了就畫殘影、冷卻條重新算，主機也知道他在衝刺）
var dash_count: int = 0:
	set(value):
		if dash_count == value:
			return
		dash_count = value
		_cd_left = dash_cd
		_trail = 0.25
		_dash_left = dash_time
## 正在變慢（操作的那台設定，每台同步，畫藍圈用）
var slowed: bool = false:
	set(value):
		slowed = value
		queue_redraw()

const OUT: String = "出局"

var _dash_left: float = 0.0
var _facing: Vector2 = Vector2.RIGHT
var _cd_left: float = 0.0
var _trail: float = 0.0
var _slow_left: float = 0.0
var _slow_factor: float = 1.0
var _burst: float = 0.0


func _init() -> void:
	var sync: NetSync = NetSync.new()                             # 主機設定的：冷卻、速度（role 由原本的 NetSync 傳；用程式加，不怕編輯器存檔時弄丟設定）
	sync.name = "TagSync"
	sync.every_frame = []
	sync.on_change = ["dash_cd", "move_speed"]
	add_child(sync)
	var mine: NetSync = NetSync.new()                             # 操作的那台算的：衝刺、變慢
	mine.name = "TagMoveSync"
	mine.every_frame = []
	mine.on_change = ["dash_count", "slowed"]
	mine.by_controller = true
	add_child(mine)


func _ready() -> void:
	super._ready()
	dash_cd = dash_cooldown
	role_changed.connect(_on_role_changed)


## 正在衝刺（剛衝完的一下下也算，撞人判斷用）
func is_dashing() -> bool:
	return _dash_left > -0.08


## 出局了（變幽靈）
func is_out() -> bool:
	return role == OUT


## 變慢（操作的那台呼叫）。factor 0.5＝速度剩一半，持續 seconds 秒
func slow(factor: float, seconds: float) -> void:
	_slow_factor = minf(_slow_factor if _slow_left > 0.0 else 1.0, factor)
	_slow_left = maxf(_slow_left, seconds)


func _physics_process(delta: float) -> void:
	_dash_left -= delta                                             # 別台的角色：dash_count 變了就知道在衝刺
	if is_simulated() and input != null:
		_move(delta)
	_update_collision()


## 操作的那台：方向、變慢、衝刺、幽靈不出場地
func _move(delta: float) -> void:
	if input.move != Vector2.ZERO:
		_facing = input.move.normalized()
	_slow_left -= delta
	slowed = _slow_left > 0.0 and not is_out()
	_apply_speed()
	_cd_left -= delta
	if not is_out() and input.action_pressed() and _cd_left <= 0.0 and NetRound.is_playing(self):
		dash_count += 1                                             # 每台都會收到，畫殘影（也會設 _dash_left）
	if _dash_left > 0.0:
		linear_velocity = _facing * dash_speed * (_slow_factor if slowed else 1.0)
	if is_out():
		_stay_in_arena()


func _process(delta: float) -> void:
	if not is_simulated():
		_cd_left -= delta
	_trail = maxf(_trail - delta, 0.0)
	_burst = maxf(_burst - delta, 0.0)
	visible = not is_out() or _any_local_out()                      # 幽靈只給出局的人看
	modulate.a = 0.45 if is_out() else 1.0
	queue_redraw()


func _apply_speed() -> void:
	var mover: TopDownMover = get_node_or_null("Mover") as TopDownMover
	if mover != null:
		mover.speed = move_speed * (_slow_factor if slowed else 1.0)


## 這台電腦有沒有人出局了（有的話就看得到幽靈）
func _any_local_out() -> bool:
	for node: Node in get_tree().get_nodes_in_group("local_player"):
		if (node as NetPlayer).role == OUT:
			return true
	return false


func _on_role_changed(new_role: String) -> void:
	if new_role == OUT:
		_burst = 0.6                                                # 爆炸的圈
	_update_collision()


## 平常：撞牆和門，跟人是「擠開」（NetPlayer 的設定）。衝刺：連擠開都沒有，直接穿過人。幽靈：什麼都穿過
func _update_collision() -> void:
	var layer: int = 4
	var mask: int = 1
	if is_out():
		layer = 0
		mask = 0
	elif _dash_left > 0.0:
		layer = 0
	if collision_layer != layer or collision_mask != mask:
		collision_layer = layer
		collision_mask = mask


## 幽靈穿牆，但飄不出場地的外牆（貼著邊時，往外的速度歸零，可以沿著邊滑）
func _stay_in_arena() -> void:
	var arena: Node = get_tree().get_first_node_in_group("arena")
	if arena == null or not arena.has_method("inner_rect"):
		return
	var area: Rect2 = (arena.call("inner_rect") as Rect2).grow(-radius)
	var at: Vector2 = global_position.clamp(area.position, area.end)
	if at == global_position:
		return
	var velocity: Vector2 = linear_velocity
	if at.x != global_position.x:
		velocity.x = 0.0
	if at.y != global_position.y:
		velocity.y = 0.0
	global_position = at
	linear_velocity = velocity
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, at))
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, velocity)


func _draw() -> void:
	if _trail > 0.0 and not is_out():                               # 衝刺殘影
		var back: Vector2 = -moving_velocity().normalized() * radius
		for i: int in 3:
			draw_circle(back * (i + 1) * 0.8, radius * (0.8 - i * 0.2), Color(color, _trail * (1.2 - i * 0.35)))
	super._draw()
	if slowed:
		draw_arc(Vector2.ZERO, radius + 7.0, 0.0, TAU, 32, Color(0.5, 0.85, 1.0), 3.0)
	if role == TagRules.IT:
		var red: Color = Color(1.0, 0.25, 0.2)
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 32, red, 4.0)
		for side: float in [-1.0, 1.0]:                             # 兩隻角
			var base: Vector2 = Vector2(side * radius * 0.5, -radius * 0.8)
			draw_colored_polygon(PackedVector2Array([base + Vector2(-5, 0), base + Vector2(5, 0), base + Vector2(side * 6, -14)]), red)
	elif role == TagRules.BOMB:
		var top: Vector2 = Vector2(0, -radius - 12.0)               # 頭上一顆炸彈
		draw_circle(top, 10.0, Color(0.1, 0.1, 0.1))
		draw_arc(top, 10.0, 0.0, TAU, 20, Color(1.0, 0.4, 0.2), 2.0)
		draw_line(top + Vector2(5, -8), top + Vector2(9, -14), Color(1.0, 0.8, 0.3), 2.0)
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 32, Color(1.0, 0.5, 0.1), 4.0)
	if _burst > 0.0:                                                # 爆炸
		var t: float = 1.0 - _burst / 0.6
		draw_circle(Vector2.ZERO, radius * (1.0 + t * 4.0), Color(1.0, 0.55, 0.15, (1.0 - t) * 0.7))
	if is_me() and not is_out() and _cd_left > 0.0:                 # 衝刺冷卻條（只畫自己的）
		var w: float = radius * 2.0
		var y: float = radius + 8.0
		draw_rect(Rect2(-w / 2.0, y, w, 4), Color(0, 0, 0, 0.5))
		draw_rect(Rect2(-w / 2.0, y, w * (1.0 - _cd_left / maxf(dash_cd, 0.01)), 4), Color(0.4, 0.9, 1.0))
