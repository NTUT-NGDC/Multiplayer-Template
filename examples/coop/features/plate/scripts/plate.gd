class_name CoopPlate
extends Zone
## 壓力板：有人站上去，同一組（「第幾組」一樣）的機關門就打開。
## 就是區域（Zone）多一個「第幾組」；也可以照 Zone 的用法把 reached 連到別的地方。
## 跟一般區域不一樣的地方：要「站在上面」才算（腳踩到板子），從旁邊擦到、跳過去不算。

## 第幾組：跟同一組的機關門連在一起
@export_range(1, 8, 1) var group: int = 1
## 箱子壓在上面也算（一個箱子算一個人）；搬在手上的不算
@export var count_boxes: bool = true

## 感應範圍左右各縮進幾像素（從旁邊擦到不算）
const INSET: float = 6.0
## 腳離板子底多近才算踩著（像素）
const FOOT_GAP: float = 6.0
## 往下找最多幾層（疊羅漢＋箱子，再多就不算）
const MAX_STACK: int = 8
## 離開要連續多久不在上面才扣掉（秒）：連線時位置抖一下、小跳一下，門不會閃
const RELEASE_TIME: float = 0.2

var _missing: Dictionary = {}                                      # 東西 → 已經連續幾秒不在上面


func _init() -> void:
	super()
	add_to_group("coop_plates")


func _ready() -> void:
	color = CoopGate.group_color(group)
	var shape: CollisionShape2D = CollisionShape2D.new()           # 自己做感應範圍（比畫出來的窄一點），Zone 就不會再做
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(maxf(size.x - INSET * 2.0, 4.0), size.y)
	shape.shape = rect
	add_child(shape)
	super()
	_label.z_index = 10                                            # 字畫在最前面（箱子、人都蓋不住）


## 進來不馬上算：每幀看誰的腳踩在板子上（_physics_process）
func _on_body_entered(_body: Node2D) -> void:
	pass


func _on_body_exited(body: Node2D) -> void:
	if Net.is_host() and (not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion()):
		_missing.erase(body)
		super._on_body_exited(body)


## 這個東西算不算：原本的群組（玩家）加上開啟時的箱子
func _counts(body: Node2D) -> bool:
	return super(body) or (count_boxes and body is Carryable)


func _physics_process(delta: float) -> void:
	if not Net.is_host():
		return
	var on_plate: Array[Node2D] = []                               # 腳直接踩在板子上的（算不算都放進來，上面的人踩著它也算）
	for body: Node2D in get_overlapping_bodies():
		if body is RigidBody2D and is_instance_valid(body) and not body.is_queued_for_deletion() and _feet_on_plate(body):   # 只看會動的（玩家、箱子）：地板、牆也碰得到板子
			on_plate.append(body)
	var standing: Array[Node2D] = []
	for body: Node2D in on_plate:
		if _counts(body):
			standing.append(body)
	for node: Node in get_tree().get_nodes_in_group("players"):    # 重量往下傳：站在箱子上、別人頭上，最底下壓在板子上就算
		var player: NetPlayer = node as NetPlayer
		if player != null and not standing.has(player) and _counts(player) and _stands_on(player, on_plate):
			standing.append(player)
	for body: Node2D in bodies_inside():
		if standing.has(body):
			_missing.erase(body)
			continue
		var away: float = float(_missing.get(body, 0.0)) + delta
		_missing[body] = away
		if away >= RELEASE_TIME or not is_instance_valid(body):
			_missing.erase(body)
			super._on_body_exited(body)
	for body: Node2D in standing:
		super._on_body_entered(body)                               # 已經在裡面的不會重算


## 這個玩家腳下踩的東西一路往下找（疊羅漢、站在箱子上），最底下有沒有壓在板子上
func _stands_on(player: NetPlayer, on_plate: Array[Node2D]) -> bool:
	if player.is_held() or not player.visible:
		return false
	var current: Node = player
	for step: int in MAX_STACK:
		var mover: PlatformMover = current.get_node_or_null("Mover") as PlatformMover
		if mover == null or not mover.on_floor:
			return false
		var below: Node2D = mover.standing_on as Node2D
		if below == null or not is_instance_valid(below):
			return false
		if on_plate.has(below):
			return true
		current = below
	return false


## 腳（碰撞形狀的底）有沒有踩到板子底下那層
func _feet_on_plate(body: Node2D) -> bool:
	var floor_y: float = global_position.y + size.y / 2.0
	return _bottom_of(body) >= floor_y - FOOT_GAP


func _bottom_of(body: Node2D) -> float:
	for child: Node in body.get_children():
		if child is CollisionShape2D and (child as CollisionShape2D).shape != null:
			var shape: CollisionShape2D = child
			return shape.global_position.y + shape.shape.get_rect().end.y * shape.global_scale.y
	return body.global_position.y


func _draw() -> void:
	var rect: Rect2 = Rect2(-size / 2.0, size)
	var pressed: bool = is_reached()
	var plate: Rect2 = Rect2(rect.position.x, rect.end.y - (4.0 if pressed else 8.0), rect.size.x, 4.0 if pressed else 8.0)   # 踩下去變扁
	draw_rect(plate, color if pressed else color.darkened(0.25))
	draw_rect(plate, color.darkened(0.6), false, 2.0)
	if _label == null:
		_label = NetLabel.make(self, Vector2(-100, -size.y / 2.0 - 26), 200)
	_label.text = "%d/%d 人" % [count, needed_count()] if needed_count() > 1 else ""   # 一個人就夠的不寫
