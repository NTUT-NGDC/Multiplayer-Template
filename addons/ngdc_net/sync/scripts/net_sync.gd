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
## 爸爸是 RigidBody2D 的話，收的那邊會自動凍結它（物理只在傳的那台算，其他台只顯示結果）。
## 例外：玩家的位置由操作它的那台電腦傳（NetPlayer 會自動處理，見 net_player.gd）。
##
## 平順：位置一秒只傳 sync_rate 次，客戶端直接跳過去會一格一格的（還有殘影）。
## 打開「平順」的話，客戶端在收到的兩個位置之間補動畫（畫面比主機晚一點點）；
## 網路不穩（Wi-Fi 時快時慢）時自動多等一點，不會停一下又跳一下。
## 一次跳很遠（傳送門、重生）就直接跳過去，不會滑過去。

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
## 收的那邊：位置（position）在兩次同步之間補動畫，不會一格一格跳
@export var smooth: bool = true

## 只在出生時傳一次的屬性（NetPlayer 用：位置之後改由操作的那台傳）
var spawn_only: PackedStringArray = []:
	set(value):
		spawn_only = value
		_rebuild()
## 放在 NetPlayer 底下時：由操作這隻角色的那台電腦傳（不是主機）。NetPlayer 會設定
var by_controller: bool = false

## 一次跳超過這麼遠（像素）＝瞬間移動，直接跳過去
const SNAP_DISTANCE: float = 200.0
## 畫面至少晚幾次傳送（網路穩的時候）
const DELAY_STEPS: float = 1.5
## 畫面最多晚幾秒（網路再不穩也不會更晚）
const MAX_DELAY: float = 0.25

## 收到的位置：[排好的時間（秒）, 位置]。時間照「每隔一次傳送」排，不照實際收到的時間（Wi-Fi 時快時慢會一頓一頓）
var _snapshots: Array[Array] = []
## 上一次收到的時間、平均隔多久收到一次、收到的時間平均差多少（抖動）
var _last_arrival: float = -1.0
var _gap: float = 0.0
var _jitter: float = 0.0
## 現在畫面晚幾秒（照抖動慢慢調）
var _delay: float = 0.0
var _target: Node2D
## 剛被傳送：這個時間之前，離傳送點太遠的位置（傳送前送出、晚到的）不要
var _hold_until: float = 0.0
var _hold_at: Vector2 = Vector2.ZERO
var _velocity: Vector2 = Vector2.ZERO


func _init() -> void:
	_rebuild()


func _ready() -> void:
	if Engine.is_editor_hint():                                   # @tool：編輯器才讀得到、存得住檢查器填的屬性（不然存檔會被清掉）
		return
	replication_interval = 1.0 / float(NetConfig.current().sync_rate)
	if is_multiplayer_authority():                                # 這台傳
		add_visibility_filter(Net.can_see)                        # 還沒載完關卡的人先不要傳，不然他會找不到節點
		Net.instance().visibility_changed.connect(_on_visibility_changed)
		update_visibility()
	elif every_frame.has("position"):                             # 這台收位置：不自己算物理，只顯示
		var body: RigidBody2D = get_node_or_null(root_path) as RigidBody2D
		if body != null:
			body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC      # （STATIC 的話區域、壓力板偵測不到它）
			body.freeze = true
		_target = get_node_or_null(root_path) as Node2D
		if _target != null:
			_target.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # 位置是這裡每幀補好的，不用物理插值
			synchronized.connect(func() -> void: record(_target.position, _now()))
			process_priority = -100                               # 比鏡頭、名牌早算，它們跟著的是補好的位置


## 收到一個位置（同步剛寫進爸爸的 position）
func record(at: Vector2, now: float) -> void:
	if now < _hold_until:
		if at.distance_to(_hold_at) > SNAP_DISTANCE * 0.5:
			if _target != null:
				_target.position = _hold_at                         # 傳送前送出的舊位置：不要
			return
		_hold_until = 0.0
	var interval: float = _interval()
	if _last_arrival >= 0.0:                                      # 量網路穩不穩
		var gap: float = minf(now - _last_arrival, MAX_DELAY)
		_gap = lerpf(_gap, gap, 0.05)
		_jitter = lerpf(_jitter, absf(gap - _gap), 0.1)
	else:
		_gap = interval
	_last_arrival = now
	var time: float = now
	if not _snapshots.is_empty():                                 # 照「每隔一次傳送」排時間；晚到的一批也排得平均
		time = clampf(float(_snapshots[-1][0]) + _gap, now - MAX_DELAY, now)
		time += (now - time) * 0.05                               # 掉了一次傳送：慢慢追回收到的時間
		var last: Array = _snapshots[-1]
		_velocity = (at - (last[1] as Vector2)) / maxf(time - float(last[0]), 0.001) if at.distance_to(last[1]) <= SNAP_DISTANCE else Vector2.ZERO
	_delay = lerpf(_delay, clampf(_gap + _jitter * 2.5 + 0.005, interval * DELAY_STEPS, MAX_DELAY), 0.1) if _delay > 0.0 else interval * DELAY_STEPS
	if not smooth:
		_snapshots = [[time, at]]
		return
	if not _snapshots.is_empty() and at.distance_to(_snapshots[-1][1]) > SNAP_DISTANCE:
		_snapshots.clear()                                        # 瞬間移動：不要滑過去
	_snapshots.append([time, at])
	if _snapshots.size() > 16:
		_snapshots.pop_front()


## 這個時間畫面上該在哪（在收到的兩個位置之間補）
func shown_position(now: float) -> Vector2:
	var at: float = now - (_delay if _delay > 0.0 else _interval() * DELAY_STEPS)
	while _snapshots.size() >= 2 and _snapshots[1][0] <= at:
		_snapshots.pop_front()
	if _snapshots.size() == 1 or at <= _snapshots[0][0]:
		return _snapshots[0][1]
	var from: Array = _snapshots[0]
	var to: Array = _snapshots[1]
	return (from[1] as Vector2).lerp(to[1], clampf((at - from[0]) / maxf(to[0] - from[0], 0.001), 0.0, 1.0))


## 收的那邊：傳送到 at（爸爸座標）。之後一下子內，離 at 太遠的位置是傳送前送出的，不要
func hold(at: Vector2, seconds: float = 1.0) -> void:
	_snapshots.clear()
	_velocity = Vector2.ZERO
	_hold_at = at
	_hold_until = _now() + seconds


## 收的那邊：看起來的速度（用最後兩個收到的位置算；跟著別人走、畫殘影用）
func velocity() -> Vector2:
	return _velocity


func _process(_delta: float) -> void:
	if _target != null and not _snapshots.is_empty() and (smooth or _snapshots.size() == 1):
		_target.position = shown_position(_now())


## 多久傳一次（秒）
func _interval() -> float:
	return replication_interval if replication_interval > 0.0 else 1.0 / 60.0


static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


func _on_visibility_changed() -> void:
	if is_inside_tree():
		update_visibility()


func _rebuild() -> void:
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	for property: String in every_frame:
		_add(config, property, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	for property: String in on_change:
		_add(config, property, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	for property: String in spawn_only:
		_add(config, property, SceneReplicationConfig.REPLICATION_MODE_NEVER)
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
