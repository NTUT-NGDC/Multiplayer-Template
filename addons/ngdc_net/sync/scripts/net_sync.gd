@tool
class_name NetSync
extends MultiplayerSynchronizer
## 同步：拖到要同步的東西底下，在檢查器填爸爸的哪些屬性要同步。主機改了，每台都會跟著變。
##
##   每幀傳：會一直變的（position、rotation）。掉了一兩次沒關係，下一次就補上
##   變了才傳：偶爾才變的（顏色、血量、開關）。只傳一次，但一定送到
##
## 屬性名字直接打（position）；要同步子節點的屬性打「子節點:屬性」（Sprite:modulate）。
## 只有主機改的才算數：客戶端自己改了，下次同步就會被蓋回去。
## 爸爸是 RigidBody2D 的話，客戶端會自動凍結它（物理只在主機算，客戶端只顯示結果）。

## 每幀都傳的屬性（會一直變的：位置、角度）
@export var every_frame: PackedStringArray = ["position"]:
	set(value):
		every_frame = value
		_rebuild()
## 變了才傳的屬性（偶爾才變的：顏色、血量、開關）
@export var on_change: PackedStringArray = []:
	set(value):
		on_change = value
		_rebuild()


func _init() -> void:
	_rebuild()


func _ready() -> void:
	if Engine.is_editor_hint():                                   # @tool：編輯器才讀得到、存得住檢查器填的屬性（不然存檔會被清掉）
		return
	replication_interval = 1.0 / float(NetConfig.current().sync_rate)
	if multiplayer.is_server():
		add_visibility_filter(Net.can_see)                        # 還沒載完關卡的人先不要傳，不然他會找不到節點
		Net.instance().visibility_changed.connect(_on_visibility_changed)
		update_visibility()
	elif get_multiplayer_authority() == 1:
		var body: RigidBody2D = get_node_or_null(root_path) as RigidBody2D
		if body != null:
			body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
			body.freeze = true


func _on_visibility_changed() -> void:
	if is_inside_tree():
		update_visibility()


func _rebuild() -> void:
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	for property: String in every_frame:
		_add(config, property, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	for property: String in on_change:
		_add(config, property, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	replication_config = config


static func _add(config: SceneReplicationConfig, property: String, mode: SceneReplicationConfig.ReplicationMode) -> void:
	property = property.strip_edges()
	if property == "":
		return
	var path: NodePath = NodePath(property if property.contains(":") else ".:" + property)
	if config.has_property(path):
		return
	config.add_property(path)
	config.property_set_spawn(path, true)
	config.property_set_replication_mode(path, mode)
