@tool
class_name TagDoor
extends StaticBody2D
## 門：站旁邊按互動鍵（1P 按 E、2P 按 Enter）。主機判斷，每台同步。
##   開著：按一下＝關上（按著不放會接著封門）
##   關著：按一下＝打開；長按＝封住
##   封住：要踹（按）好幾下才打開；沒人踹的話，過一陣子自己鬆開變回關著
## 所有時間都在檢查器調。拖 door.tscn 進關卡，改「大小」轉成橫的或直的。

## 開了、關了、封住了、被踹了一下（每台都會收到）
signal state_changed(state: int)

enum State { OPEN, CLOSED, SEALED }

@export_group("外觀")
## 門的大小（像素）。直的門寬小高大，橫的門寬大高小
@export var size: Vector2 = Vector2(16, 80):
	set(value):
		size = value
		_rebuild()
## 一開始是開著還是關著
@export_enum("開著", "關著") var start_state: int = 0
## 門的顏色
@export var color: Color = Color(0.62, 0.42, 0.24)

@export_group("時間")
## 按多久以內算「按一下」（超過就算長按）
@export_range(0.05, 1.0, 0.05, "suffix:秒") var tap_seconds: float = 0.25
## 長按幾秒封住門
@export_range(0.1, 10.0, 0.1, "suffix:秒") var seal_seconds: float = 1.5
## 封住的門要踹幾下才開
@export_range(1, 20, 1) var kicks_needed: int = 3
## 每踹一下至少隔幾秒（一直狂按不算）
@export_range(0.0, 3.0, 0.05, "suffix:秒") var kick_interval: float = 0.5
## 封住幾秒後自己鬆開（變回關著）
@export_range(1.0, 60.0, 0.5, "suffix:秒") var seal_lasts: float = 8.0
## 被踹開之後幾秒內不能再封
@export_range(0.0, 30.0, 0.5, "suffix:秒") var reseal_block: float = 5.0

@export_group("誰能用")
## 離門多近才按得到（像素，從門的邊算）
@export_range(8, 200, 1, "suffix:px") var reach: float = 36.0
## 這個角色不能用（例如出局的幽靈）。空著＝誰都可以
@export var ignore_role: String = "出局"

## 現在的狀態（主機改，每台同步）
var state: int = State.OPEN:
	set(value):
		if state == value:
			return
		state = value
		_update_collision()
		queue_redraw()
		if not Engine.is_editor_hint():
			state_changed.emit(state)
## 封門進度 0～1（主機改，每台同步）
var progress: float = 0.0:
	set(value):
		progress = value
		queue_redraw()
## 封住後被踹了幾下（主機改，每台同步）
var kicks: int = 0:
	set(value):
		if value > kicks:
			_shake = 0.15                                           # 被踹一下：門抖一下
		kicks = value
		queue_redraw()

var _shape: CollisionShape2D
var _label: Label
## 每個玩家按住多久了（沒按＝不在裡面）
var _held: Dictionary = {}
## 這次按下已經做過事了（關門、踹門、封門），放開時不要再開門
var _used: Dictionary = {}
var _seal_left: float = 0.0
var _block_left: float = 0.0
var _kick_wait: float = 0.0
var _shake: float = 0.0
var _prompt: String = ""


func _init() -> void:
	collision_layer = 1                                           # 跟牆一樣：擋玩家
	collision_mask = 0
	if Engine.is_editor_hint():
		return
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["state", "progress", "kicks"]
	add_child(sync)


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	state = State.CLOSED if start_state == 1 else State.OPEN
	_update_collision()
	_label = NetLabel.make(self, Vector2(-120, -size.y / 2.0 - 32), 240)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape == null:
		_shape = CollisionShape2D.new()
		add_child(_shape)
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = size
	_shape.shape = box
	_update_collision()
	queue_redraw()


func _update_collision() -> void:
	if _shape != null:
		_shape.set_deferred("disabled", state == State.OPEN and not Engine.is_editor_hint())


## 主機用：直接設定開、關、封（測試、機關用）
func set_state(value: int) -> void:
	state = value
	kicks = 0
	progress = 0.0
	_seal_left = seal_lasts if value == State.SEALED else 0.0


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_update_prompt()
	if not Net.is_host():
		return
	_seal_left -= delta
	_block_left -= delta
	_kick_wait -= delta
	if state == State.SEALED and _seal_left <= 0.0:
		set_state(State.CLOSED)                                   # 封太久，自己鬆開
	if not NetRound.is_playing(self):
		return
	var best: float = 0.0
	var seen: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player == null or player.input == null or not _can_use(player):
			continue
		var id: int = player.peer_id
		seen[id] = true
		if not player.input.interact_held:
			if _held.has(id) and not _used.get(id, false) and state == State.CLOSED and float(_held[id]) < tap_seconds:
				set_state(State.OPEN)                             # 按一下：開門
			_held.erase(id)
			continue
		if not _held.has(id):                                     # 剛按下
			_held[id] = 0.0
			_used[id] = false
			_on_press(id)
			continue
		_held[id] = float(_held[id]) + delta
		if state == State.CLOSED and _block_left <= 0.0 and float(_held[id]) >= tap_seconds:
			best = maxf(best, float(_held[id]) / seal_seconds)
			if float(_held[id]) >= seal_seconds:
				set_state(State.SEALED)                           # 長按夠久：封住
				_used[id] = true
				best = 0.0
				break
	for id: int in _held.keys():
		if not seen.has(id):
			_held.erase(id)                                       # 走開了就不算
	if state != State.SEALED:
		progress = minf(best, 1.0)


func _on_press(id: int) -> void:
	match state:
		State.OPEN:
			if not _blocked():
				set_state(State.CLOSED)                           # 按一下：關門（按著不放會接著封）
				_used[id] = true
		State.SEALED:
			_used[id] = true
			if _kick_wait > 0.0:
				return
			_kick_wait = kick_interval
			kicks += 1                                            # 踹一下
			if kicks >= kicks_needed:
				set_state(State.OPEN)
				_block_left = reseal_block


## 這個玩家按得到門嗎（夠近、不是被排除的角色）
func _can_use(player: NetPlayer) -> bool:
	if ignore_role != "" and player.role == ignore_role:
		return false
	return _local_rect().grow(reach).has_point(to_local(player.global_position))


## 門口有人站著（關不起來）
func _blocked() -> bool:
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player != null and _local_rect().grow(player.radius - 2.0).has_point(to_local(player.global_position)):
			return true
	return false


func _local_rect() -> Rect2:
	return Rect2(-size / 2.0, size)


func _update_prompt() -> void:
	var key: String = ""
	for node: Node in get_tree().get_nodes_in_group("local_player"):
		var player: NetPlayer = node as NetPlayer
		if _can_use(player):
			key = "Enter" if player.is_guest() else "E"
	var text: String = ""
	if key != "":
		match state:
			State.OPEN: text = key + " 關門"
			State.CLOSED: text = key + " 開門／長按封門"
			State.SEALED: text = "%s 踹門 %d/%d" % [key, kicks, kicks_needed]
	elif state == State.SEALED:
		text = "封住 %d/%d" % [kicks, kicks_needed]
	if text != _prompt:
		_prompt = text
		_label.text = text


func _process(delta: float) -> void:
	if _shake > 0.0:
		_shake = maxf(_shake - delta, 0.0)
		queue_redraw()


func _draw() -> void:
	var rect: Rect2 = _local_rect()
	if _shake > 0.0:
		rect.position += Vector2(randf_range(-3, 3), randf_range(-3, 3))
	if state == State.OPEN:
		draw_rect(rect, Color(color, 0.18))                       # 開著：淡淡的框
		draw_rect(rect, Color(color, 0.5), false, 2.0)
	else:
		draw_rect(rect, color if state == State.CLOSED else color.darkened(0.35))
		draw_rect(rect, color.darkened(0.5), false, 2.0)
	if state == State.SEALED:                                     # 封住：釘兩條木板
		var plank: Color = Color(0.85, 0.75, 0.5)
		draw_line(rect.position, rect.end, plank, 5.0)
		draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), plank, 5.0)
	if progress > 0.0:                                            # 封門進度條
		var bar: Rect2 = Rect2(-24, -size.y / 2.0 - 10, 48, 5)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y)), Color(1.0, 0.8, 0.3))
