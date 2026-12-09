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
## 傳的那台會附上「這個位置是第幾個物理幀的」（stamp），收的那邊照它排時間，不照收到的時間；
## 真的等不到下一個位置時，照最後的速度往前走一下（最多 0.1 秒），不會停住，等到了再慢慢對回去。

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
## 等不到下一個位置時，最多照速度往前猜幾秒
const MAX_EXTRAPOLATE: float = 0.1
## 猜錯了，多快對回去（越大越快）
const CORRECT_SPEED: float = 12.0

## 傳的那邊：這個位置是什麼時候的（傳的那台的時間，秒）。跟位置一起傳，收的那邊用它排時間
var stamp: float = 0.0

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
## 用 stamp 排時間：上一個 stamp、「收到的時間 − stamp」最小大概多少（網路本來就要這麼久）
var _last_stamp: float = 0.0
var _clock: float = 0.0
## 猜錯（等不到、照速度往前猜）時，畫面跟正確位置差多少（慢慢縮成 0）
var _offset: Vector2 = Vector2.ZERO
## 傳的那邊：stamp 用物理幀（爸爸是物理物體，位置一秒只變 physics_ticks 次）還是畫面幀
var _stamp_physics: bool = false
var _stamp_process: bool = false


func _init() -> void:
	_rebuild()


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		_rebuild()                                                # 進場景後才知道 stamp 的路徑（自己的名字）


func _ready() -> void:
	if Engine.is_editor_hint():                                   # @tool：編輯器才讀得到、存得住檢查器填的屬性（不然存檔會被清掉）
		return
	replication_interval = 1.0 / float(NetConfig.current().sync_rate)
	if is_multiplayer_authority():                                # 這台傳
		add_visibility_filter(Net.can_see)                        # 還沒載完關卡的人先不要傳，不然他會找不到節點
		Net.instance().visibility_changed.connect(_on_visibility_changed)
		update_visibility()
		if every_frame.has("position"):
			_stamp_physics = get_node_or_null(root_path) is PhysicsBody2D
			_stamp_process = not _stamp_physics
	elif every_frame.has("position"):                             # 這台收位置：不自己算物理，只顯示
		var body: RigidBody2D = get_node_or_null(root_path) as RigidBody2D
		if body != null:
			body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC      # （STATIC 的話區域、壓力板偵測不到它）
			body.freeze = true
		_target = get_node_or_null(root_path) as Node2D
		if _target != null:
			_target.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # 位置是這裡每幀補好的，不用物理插值
			synchronized.connect(func() -> void: record(_target.position, _now(), stamp))
			process_priority = -100                               # 比鏡頭、名牌早算，它們跟著的是補好的位置


## 收到一個位置（同步剛寫進爸爸的 position）。sent_at＝傳的那台附的 stamp（0＝沒有，照收到的時間排）
func record(at: Vector2, now: float, sent_at: float = 0.0) -> void:
	if now < _hold_until:
		if at.distance_to(_hold_at) > SNAP_DISTANCE * 0.5:
			if _target != null:
				_target.position = _hold_at                         # 傳送前送出的舊位置：不要
			return
		_hold_until = 0.0
	var interval: float = _interval()
	var time: float = now
	if sent_at > 0.0:
		if _last_stamp > 0.0 and sent_at <= _last_stamp:
			return                                                # 比上一個還舊（晚到）：不要
		time = _stamped_time(sent_at, now, interval)
	else:
		if _last_arrival >= 0.0:                                  # 量網路穩不穩
			var gap: float = minf(now - _last_arrival, MAX_DELAY)
			_gap = lerpf(_gap, gap, 0.05)
			_jitter = lerpf(_jitter, absf(gap - _gap), 0.1)
		else:
			_gap = interval
		_last_arrival = now
		if not _snapshots.is_empty():                             # 照「每隔一次傳送」排時間；晚到的一批也排得平均
			time = clampf(float(_snapshots[-1][0]) + _gap, now - MAX_DELAY, now)
			time += (now - time) * 0.05                           # 掉了一次傳送：慢慢追回收到的時間
	var before: Vector2 = at
	var continuous: bool = smooth and not _snapshots.is_empty() and at.distance_to(_snapshots[-1][1]) <= SNAP_DISTANCE
	if continuous:
		before = shown_position(now) + _offset                    # 收到之前畫面在哪（可能是猜的）
		time = maxf(time, float(_snapshots[-1][0]) + 0.001)
	if not _snapshots.is_empty():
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
	_offset = Vector2.ZERO
	if continuous:                                                # 之前猜錯了：從畫面現在的位置慢慢對回去，不要一下跳過去
		var jump: Vector2 = before - shown_position(now)
		if jump.length() < SNAP_DISTANCE * 0.5:
			_offset = jump


## 用傳的那台的時間排：stamp ＋「網路最快要多久」。網路慢的那幾次算抖動，畫面多等一點
func _stamped_time(sent_at: float, now: float, interval: float) -> float:
	var travel: float = now - sent_at
	if _last_stamp > 0.0:
		_gap = lerpf(_gap, minf(sent_at - _last_stamp, MAX_DELAY), 0.05)
		_clock = lerpf(_clock, travel, 0.3) if travel < _clock else lerpf(_clock, travel, 0.005)
		_jitter = lerpf(_jitter, maxf(travel - _clock, 0.0), 0.1)
	else:
		_gap = interval
		_clock = travel
	_last_stamp = sent_at
	return sent_at + _clock


## 這個時間畫面上該在哪（在收到的兩個位置之間補）
func shown_position(now: float) -> Vector2:
	var at: float = now - (_delay if _delay > 0.0 else _interval() * DELAY_STEPS)
	while _snapshots.size() >= 2 and _snapshots[1][0] <= at:
		_snapshots.pop_front()
	if _snapshots.size() == 1 and smooth and at > _snapshots[0][0]:   # 等不到下一個：照速度往前猜一下，不要停住
		return (_snapshots[0][1] as Vector2) + _velocity * minf(at - float(_snapshots[0][0]), MAX_EXTRAPOLATE)
	if _snapshots.size() == 1 or at <= _snapshots[0][0]:
		return _snapshots[0][1]
	var from: Array = _snapshots[0]
	var to: Array = _snapshots[1]
	return (from[1] as Vector2).lerp(to[1], clampf((at - from[0]) / maxf(to[0] - from[0], 0.001), 0.0, 1.0))


## 收的那邊：傳送到 at（爸爸座標）。之後一下子內，離 at 太遠的位置是傳送前送出的，不要
func hold(at: Vector2, seconds: float = 1.0) -> void:
	_snapshots.clear()
	_velocity = Vector2.ZERO
	_offset = Vector2.ZERO
	_hold_at = at
	_hold_until = _now() + seconds


## 收的那邊：看起來的速度（用最後兩個收到的位置算；跟著別人走、畫殘影用）
func velocity() -> Vector2:
	return _velocity


func _physics_process(_delta: float) -> void:
	if _stamp_physics:                                            # 物理物體的位置照物理幀變：stamp 也照物理幀，間隔才準
		stamp = float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)


func _process(delta: float) -> void:
	if _stamp_process:
		stamp = _now()
	if _target != null and not _snapshots.is_empty() and (smooth or _snapshots.size() == 1):
		_target.position = display_position(_now(), delta)


## 這一幀畫在哪：補好的位置＋還沒對回去的誤差（誤差慢慢縮小）
func display_position(now: float, delta: float) -> Vector2:
	_offset *= exp(-CORRECT_SPEED * delta)
	return shown_position(now) + _offset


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
	if every_frame.has("position") and is_inside_tree() and not Engine.is_editor_hint():
		var root: Node = get_node_or_null(root_path)
		if root != null:                                          # stamp 跟位置一起傳（路徑從爸爸算，例如 MoveSync:stamp）
			_add(config, String(root.get_path_to(self)) + ":stamp", SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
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
