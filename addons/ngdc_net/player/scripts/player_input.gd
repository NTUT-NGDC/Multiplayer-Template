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
	set_multiplayer_authority(owner_id(), true)                   # 這隻角色的玩家才能送輸入


func _ready() -> void:
	var sync: MultiplayerSynchronizer = get_node("InputSync") as MultiplayerSynchronizer
	sync.replication_interval = 1.0 / float(NetConfig.current().sync_rate)
	if multiplayer.is_server() and is_multiplayer_authority():
		# 主機自己的輸入：還沒載完關卡的人（在大廳等下一局）先不要傳，不然他會找不到節點
		sync.add_visibility_filter(Net.can_see)
		Net.instance().visibility_changed.connect(_on_visibility_changed)
		sync.update_visibility()


func _on_visibility_changed() -> void:
	if is_inside_tree():
		(get_node("InputSync") as MultiplayerSynchronizer).update_visibility()


## 這隻角色是哪個玩家的（看爸爸的名字 Player2 → 2；沒照這個取名就算主機 1）
func owner_id() -> int:
	var parent_name: String = get_parent().name
	if parent_name.begins_with("Player") and parent_name.substr(6).is_valid_int():
		return parent_name.substr(6).to_int()
	return 1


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
	move = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	interact_held = Input.is_action_pressed(interact_action)
	action_held = _any_pressed(action_actions)
	if _any_just_pressed(jump_actions):
		jump_count += 1
	if _any_just_pressed(action_actions):
		action_count += 1


static func _any_pressed(actions: Array[StringName]) -> bool:
	for action: StringName in actions:
		if InputMap.has_action(action) and Input.is_action_pressed(action):
			return true
	return false


static func _any_just_pressed(actions: Array[StringName]) -> bool:
	for action: StringName in actions:
		if InputMap.has_action(action) and Input.is_action_just_pressed(action):
			return true
	return false
