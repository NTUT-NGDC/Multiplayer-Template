class_name Zone
extends Area2D
## 區域：誰進來、誰離開、裡面有幾個人。壓力板、終點、安全區、得分區都用它。
## 主機判斷，每台都會收到 signal。
##
## 用法：拖 zone.tscn 進關卡，調「大小」「需要幾個人」，在檢查器把 reached 連到要發生的事
##   （例：兩個人都站上去 → 門打開；全員到終點 → net_round.end_round("逃出去了！")）。

## 有東西進來（每台都會收到）
signal entered(body: Node2D)
## 有東西離開（每台都會收到）
signal exited(body: Node2D)
## 裡面的數量變了（每台都會收到）
signal count_changed(count: int)
## 人數到了（每台都會收到）
signal reached()
## 人數又不夠了（每台都會收到）
signal unreached()

@export_group("規則")
## 算哪個群組的東西（預設只算玩家）
@export var count_group: StringName = &"players"
## 需要幾個才算「到了」。0＝這一局的全部玩家
@export_range(0, 64, 1) var needed: int = 1

@export_group("外觀")
## 大小（像素，底下沒有 CollisionShape2D 時用）
@export var size: Vector2 = Vector2(96, 96):
	set(value):
		size = value
		queue_redraw()
## 顏色
@export var color: Color = Color(0.4, 0.9, 0.5)
## 顯示字（空著就不顯示）
@export var label: String = ""

## 裡面有幾個（主機改，每台同步）
var count: int = 0:
	set(value):
		if count == value:
			return
		var was_reached: bool = is_reached()
		count = value
		queue_redraw()
		count_changed.emit(count)
		if is_reached() and not was_reached:
			reached.emit()
		elif was_reached and not is_reached():
			unreached.emit()

var _inside: Array[Node2D] = []
var _label: Label


func _init() -> void:
	collision_layer = 0
	collision_mask = 5                                            # 偵測第 1 層（擋路：箱子之類）和第 3 層（玩家）
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["count"]
	add_child(sync)


func _ready() -> void:
	var has_shape: bool = false
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			has_shape = true
	if not has_shape:
		var shape: CollisionShape2D = CollisionShape2D.new()
		var rect: RectangleShape2D = RectangleShape2D.new()
		rect.size = size
		shape.shape = rect
		add_child(shape)
	_label = NetLabel.make(self, Vector2(-maxf(size.x, 200) / 2.0, -size.y / 2.0 - 30), maxf(size.x, 200))
	if Net.is_host():
		body_entered.connect(_on_body_entered)
		body_exited.connect(_on_body_exited)


## 需要的數量（0＝全部玩家）
func needed_count() -> int:
	return needed if needed > 0 else maxi(Net.game_player_ids().size(), 1)


func is_reached() -> bool:
	return count >= needed_count()


## 主機用：現在裡面有哪些
func bodies_inside() -> Array[Node2D]:
	return _inside.duplicate()


## 這個東西算不算（預設：在 count_group 群組裡的）。子類別可以改寫
func _counts(body: Node2D) -> bool:
	return body.is_in_group(count_group)


func _on_body_entered(body: Node2D) -> void:
	if not _counts(body) or _inside.has(body):
		return
	_inside.append(body)
	Net.emit_everywhere(self, &"entered", [body])
	count = _inside.size()


func _on_body_exited(body: Node2D) -> void:
	if not _inside.has(body):
		return
	_inside.erase(body)
	if is_instance_valid(body) and body.is_inside_tree():
		Net.emit_everywhere(self, &"exited", [body])
	count = _inside.size()


func _draw() -> void:
	var rect: Rect2 = Rect2(-size / 2.0, size)
	draw_rect(rect, Color(color, 0.25 if not is_reached() else 0.5))
	draw_rect(rect, color, false, 2.0)
	var text: String = label
	if needed != 1 or label == "":
		text += "（%d/%d）" % [count, needed_count()]
	if _label == null:
		_label = NetLabel.make(self, Vector2(-maxf(size.x, 200) / 2.0, -size.y / 2.0 - 30), maxf(size.x, 200))
	_label.text = text
