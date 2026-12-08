class_name PlayerInput
extends Node
## 玩家的輸入：操作這隻角色的那台電腦讀鍵盤，送到主機；主機照輸入算移動。
##
## 角色的程式只讀這裡，**不要直接讀 Input**（不然主機會拿主機自己的鍵盤去動別人的角色）：
##   input.move                方向（WASD／方向鍵），長度 0～1
##   input.jump_pressed()      剛按下跳（主機用：讀一次就算用掉）
##   input.action_pressed()    剛按下動作鍵（J／空白）
##   input.interact_held       正按著互動（E）
##   input.action_held         正按著動作鍵
## 一局還沒開始（倒數中）或已經結束時，輸入都是 0。
##
## 同一台電腦兩個人（Net.add_guest()）時自動分開按鍵：
##   1P：WASD、E、空白／J　　2P：方向鍵、Enter、右 Ctrl
## 只有一個人時跟原本一樣，WASD 和方向鍵都能動。

@export_group("按鍵")
## 跳躍用哪些按鍵（輸入對應的名字）
@export var jump_actions: Array[StringName] = [&"move_up", &"attack"]
## 動作鍵用哪些按鍵
@export var action_actions: Array[StringName] = [&"attack"]
## 互動鍵
@export var interact_action: StringName = &"interact"

## 方向，長度 0～1
var move: Vector2 = Vector2.ZERO
## 正按著互動
var interact_held: bool = false
## 正按著動作鍵
var action_held: bool = false
## 按了幾次跳（用次數傳，掉一幀也不會漏掉）
var jump_count: int = 0
## 按了幾次動作鍵
var action_count: int = 0

var _jump_used: int = 0
var _action_used: int = 0

## 1P、2P 分開用的按鍵（Net 一開始用程式加進 InputMap，不用改 project.godot）
const P1_KEYS: Dictionary = {&"p1_up": [KEY_W], &"p1_down": [KEY_S], &"p1_left": [KEY_A], &"p1_right": [KEY_D]}
const P2_KEYS: Dictionary = {
	&"p2_up": [KEY_UP], &"p2_down": [KEY_DOWN], &"p2_left": [KEY_LEFT], &"p2_right": [KEY_RIGHT],
	&"p2_interact": [KEY_ENTER, KEY_KP_ENTER], &"p2_action": [KEY_CTRL],
}
## 原本的動作 → 1P／2P 要讀的動作（2P 沒有對應的動作就不讀，免得用到 1P 的鍵）
const P1_ACTIONS: Dictionary = {&"move_up": &"p1_up", &"move_down": &"p1_down", &"move_left": &"p1_left", &"move_right": &"p1_right"}
const P2_ACTIONS: Dictionary = {
	&"move_up": &"p2_up", &"move_down": &"p2_down", &"move_left": &"p2_left", &"move_right": &"p2_right",
	&"interact": &"p2_interact", &"attack": &"p2_action",
}


func _init() -> void:
	var sync: MultiplayerSynchronizer = MultiplayerSynchronizer.new()
	sync.name = "InputSync"
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	for property: String in ["move", "interact_held", "action_held", "jump_count", "action_count"]:
		var path: NodePath = NodePath(".:" + property)
		config.add_property(path)
		config.property_set_spawn(path, false)
		config.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS if property == "move" else SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	sync.replication_config = config
	add_child(sync)


func _enter_tree() -> void:
	set_multiplayer_authority(owner_id(), true)                   # 操作這隻角色的那台電腦才能送輸入


func _ready() -> void:
	setup_keys()
	var sync: MultiplayerSynchronizer = get_node("InputSync") as MultiplayerSynchronizer
	sync.replication_interval = 0.0                               # 每幀都送：按鍵早一點到主機（輸入很小，不怕流量）
	if multiplayer.is_server() and is_multiplayer_authority():
		# 主機自己的輸入：還沒載完關卡的人（在大廳等下一局）先不要傳，不然他會找不到節點
		sync.add_visibility_filter(Net.can_see)
		Net.instance().visibility_changed.connect(_on_visibility_changed)
		sync.update_visibility()


func _on_visibility_changed() -> void:
	if is_inside_tree():
		(get_node("InputSync") as MultiplayerSynchronizer).update_visibility()


## 這隻角色是哪個玩家的（看爸爸的名字 Player2 → 2、2P 是 Player-2；沒照這個取名就算主機 1）
func player_id() -> int:
	var parent_name: String = get_parent().name
	if parent_name.begins_with("Player") and parent_name.substr(6).is_valid_int():
		return parent_name.substr(6).to_int()
	return 1


## 操作這隻角色的是哪台電腦（2P 跟 1P 是同一台）
func owner_id() -> int:
	return absi(player_id())


## 這台電腦上的第幾個人：0＝只有一個人（WASD、方向鍵都能用）、1＝1P、2＝2P
func keyboard_slot() -> int:
	if player_id() < 0:
		return 2
	return 1 if get_tree().get_nodes_in_group("local_player").size() > 1 else 0


## 把原本的動作換成這個人要讀的（例：2P 的 move_up → p2_up）。空的＝這個人沒有這個鍵
static func local_action(action: StringName, slot: int) -> StringName:
	if slot == 1:
		return P1_ACTIONS.get(action, action)
	if slot == 2:
		if P2_ACTIONS.has(action):
			return P2_ACTIONS[action]
		var guest_action: StringName = StringName("p2_" + action)
		return guest_action if InputMap.has_action(guest_action) else &""
	return action


## 把 1P、2P 的按鍵加進 InputMap（Net 一開始會叫，重複叫沒關係）
static func setup_keys() -> void:
	for keys: Dictionary in [P1_KEYS, P2_KEYS]:
		for action: StringName in keys:
			if InputMap.has_action(action):
				continue
			InputMap.add_action(action)
			for key: Key in keys[action]:
				var event: InputEventKey = InputEventKey.new()
				event.physical_keycode = key
				if action == &"p2_action":
					event.location = KEY_LOCATION_RIGHT              # 右 Ctrl（左 Ctrl 不算）
				InputMap.action_add_event(action, event)


## 剛按下跳（主機讀一次就算用掉）
func jump_pressed() -> bool:
	if jump_count == _jump_used:
		return false
	_jump_used = jump_count
	return true


## 剛按下動作鍵（主機讀一次就算用掉）
func action_pressed() -> bool:
	if action_count == _action_used:
		return false
	_action_used = action_count
	return true


func _physics_process(_delta: float) -> void:
	if not is_multiplayer_authority():
		return
	if not NetRound.is_playing(self):
		move = Vector2.ZERO
		interact_held = false
		action_held = false
		return
	var slot: int = keyboard_slot()
	move = Input.get_vector(local_action(&"move_left", slot), local_action(&"move_right", slot), local_action(&"move_up", slot), local_action(&"move_down", slot))
	interact_held = _pressed(local_action(interact_action, slot))
	action_held = _any_pressed(action_actions, slot)
	if _any_just_pressed(jump_actions, slot):
		jump_count += 1
	if _any_just_pressed(action_actions, slot):
		action_count += 1


static func _pressed(action: StringName) -> bool:
	return action != &"" and InputMap.has_action(action) and Input.is_action_pressed(action)


static func _any_pressed(actions: Array[StringName], slot: int) -> bool:
	for action: StringName in actions:
		if _pressed(local_action(action, slot)):
			return true
	return false


static func _any_just_pressed(actions: Array[StringName], slot: int) -> bool:
	for action: StringName in actions:
		var local: StringName = local_action(action, slot)
		if local != &"" and InputMap.has_action(local) and Input.is_action_just_pressed(local):
			return true
	return false
