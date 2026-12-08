class_name Pickup
extends Area2D
## 撿東西：玩家碰到就撿走（加分或拿到道具），過幾秒在原地或別處重生。
## 主機判斷，兩個人同時碰到只有一個人拿到；每台都會收到 picked。
##
## 用法：拖 pickup.tscn 進關卡，調「加幾分」「幾秒後重生」「重生在哪」。
##   加分：關卡裡有計分板（scoreboard.tscn）就自動加，不用接線
##   道具：在檢查器把 picked 連到要發生的事（補血、加速、開門……），參數是撿到的玩家
##   重生在別處：「重生在哪」選「底下的點隨機」，在它底下放幾個 Marker2D 當候選位置；
##     或選「範圍裡隨機」，調「重生範圍」
## 範圍：底下沒有 CollisionShape2D 的話，自動做一個圓（半徑在「大小」改）。

## 有人撿到了（每台都會收到）。by 是撿到的玩家
signal picked(by: NetPlayer)
## 又出現了（每台都會收到）
signal respawned()

enum Place { HERE, MARKERS, AREA }

@export_group("規則")
## 撿到加幾分（要有計分板）。0＝不加分，只當道具
@export_range(-99, 99, 1) var points: int = 1
## 幾秒後重生。0＝撿一次就沒了
@export_range(0.0, 120.0, 0.1, "suffix:秒") var respawn_seconds: float = 5.0
## 重生在哪
@export_enum("原地", "底下的點隨機", "範圍裡隨機") var respawn_place: int = Place.HERE
## 「範圍裡隨機」的範圍（以一開始的位置為中心，像素）
@export var respawn_area: Vector2 = Vector2(400, 200)
## 只有這個角色能撿（玩家的 role，例如 "鬼"）。空著＝誰都可以
@export var only_role: String = ""
## 一局還沒開始或已經結束時撿不到
@export var only_while_playing: bool = true

@export_group("外觀")
## 形狀
@export_enum("圓", "星星", "方塊") var shape: int = 1:
	set(value):
		shape = value
		queue_redraw()
## 大小（半徑，像素）
@export_range(4, 128, 1, "suffix:px") var radius: float = 16.0:
	set(value):
		radius = value
		queue_redraw()
## 顏色
@export var color: Color = Color(1.0, 0.82, 0.2):
	set(value):
		color = value
		queue_redraw()
## 上面的字（空著就不顯示）
@export var label: String = ""

## 被撿走了、還沒重生（主機改，每台同步）
var taken: bool = false:
	set(value):
		if taken == value:
			return
		taken = value
		queue_redraw()
		if _label != null:
			_label.visible = not taken

var _timer: float = 0.0
var _home: Vector2
var _spots: Array[Vector2] = []
var _label: Label


func _init() -> void:
	collision_layer = 0
	collision_mask = 4                                            # 只偵測第 3 層（玩家）
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["position", "taken"]
	add_child(sync)


func _ready() -> void:
	var has_shape: bool = false
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			has_shape = true
	if not has_shape:
		var collision: CollisionShape2D = CollisionShape2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = radius
		collision.shape = circle
		add_child(collision)
	_home = global_position
	for child: Node in get_children():
		if child is Marker2D:
			_spots.append((child as Marker2D).global_position)       # 先記下來：點跟著它移動，之後就不準了
	if label != "":
		_label = NetLabel.make(self, Vector2(-100, -radius - 30), 200)
		_label.text = label
		_label.visible = not taken


func _physics_process(delta: float) -> void:
	if not Net.is_host():
		return
	if taken:
		if respawn_seconds <= 0.0:
			return
		_timer -= delta
		if _timer <= 0.0:
			respawn()
		return
	if only_while_playing and not NetRound.is_playing(self):
		return
	for body: Node2D in get_overlapping_bodies():
		var player: NetPlayer = body as NetPlayer
		if player != null and player.collision_layer != 0 and (only_role == "" or player.role == only_role):
			_take(player)
			return


## 主機用：馬上重生（不等時間）
func respawn() -> void:
	if not Net.is_host():
		return
	global_position = _next_spot()
	reset_physics_interpolation()                                 # 直接出現在新的地方
	taken = false
	Net.emit_everywhere(self, &"respawned")


func _take(player: NetPlayer) -> void:
	taken = true
	_timer = respawn_seconds
	if points != 0:
		var board: ScoreBoard = ScoreBoard.find(self)
		if board != null:
			board.add(player, points)
	Net.emit_everywhere(self, &"picked", [player])


## 下一次出現的位置（全域座標）
func _next_spot() -> Vector2:
	match respawn_place:
		Place.MARKERS:
			if _spots.is_empty():
				return _home
			var choices: Array[Vector2] = _spots.filter(func(spot: Vector2) -> bool: return spot.distance_to(global_position) > 1.0)
			if choices.is_empty():
				choices = _spots
			return choices.pick_random()
		Place.AREA:
			return _home + Vector2(randf_range(-0.5, 0.5) * respawn_area.x, randf_range(-0.5, 0.5) * respawn_area.y)
	return _home


func _draw() -> void:
	if taken:
		return
	var edge: Color = color.darkened(0.45)
	match shape:
		0:
			draw_circle(Vector2.ZERO, radius, color)
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, edge, 2.0)
		1:
			var points_list: PackedVector2Array = PackedVector2Array()
			for i: int in 10:
				var angle: float = -PI / 2.0 + i * PI / 5.0
				points_list.append(Vector2.from_angle(angle) * (radius if i % 2 == 0 else radius * 0.45))
			draw_colored_polygon(points_list, color)
			points_list.append(points_list[0])
			draw_polyline(points_list, edge, 2.0)
		_:
			var rect: Rect2 = Rect2(-Vector2.ONE * radius * 0.8, Vector2.ONE * radius * 1.6)
			draw_rect(rect, color)
			draw_rect(rect, edge, false, 2.0)
