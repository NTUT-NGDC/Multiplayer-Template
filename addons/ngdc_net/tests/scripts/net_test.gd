extends Node
## 連線測試：這個行程當主機，再開一個 Godot 行程當客戶端，兩邊在這台電腦上連線。
##   godot --headless --path . res://addons/ngdc_net/tests/net_test.tscn
## 測：沒連線時的行為、找房間（廣播）、加入、名單、事件、一起換關卡、生玩家、同步、客戶端輸入、主機判定通知大家。
## 全部通過 exit code 0；客戶端的結果會用事件傳回主機一起算。

const LEVEL: String = "res://addons/ngdc_net/tests/net_test_level.tscn"
const PORT: int = 17777
const TIMEOUT: float = 40.0

var _is_client: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _client_report: Dictionary = {}
var _events: Array[Dictionary] = []


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()                             # 換場景時換掉的是它，測試節點留著
	placeholder.name = "Placeholder"
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	get_tree().create_timer(TIMEOUT).timeout.connect(func() -> void: _finish("超過 %d 秒，測試卡住了" % int(TIMEOUT)))
	Net.instance().event.connect(func(event_name: String, data: Dictionary, from_id: int) -> void:
		_events.append({"name": event_name, "data": data, "from": from_id}))
	await get_tree().process_frame
	if _is_client:
		await _client()
	else:
		await _host()


# ---------------------------------------------------------
# 主機
# ---------------------------------------------------------

func _host() -> void:
	print("[連線測試] 主機")
	_offline_checks()
	Net.instance().set_my_name("測試主機", false)
	_check(Net.host(PORT, 4) == OK, "開房成功")
	_check(Net.is_online() and Net.is_host() and Net.my_id() == 1, "開房後：連線中、是主機、編號 1")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://net_test_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://addons/ngdc_net/tests/net_test.tscn", "--", "--client"]
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	_check(_client_pid > 0, "開客戶端行程")

	await _wait(func() -> bool: return Net.instance().players.size() == 2, 20.0)
	_check(Net.instance().players.size() == 2, "客戶端加入：名單有 2 人")
	var client_id: int = _other_id()
	_check(Net.player_name(client_id) == "測試客戶端", "客戶端的名字傳到主機")
	_check(Net.player_color(client_id) != Net.player_color(1), "兩個人的顏色不一樣")

	await _wait(func() -> bool: return _has_event("哈囉", client_id), 5.0)
	_check(_has_event("哈囉", client_id), "收到客戶端發的事件（from 是客戶端）")
	Net.send("主機事件", {"n": 7})

	var config: NetConfig = NetConfig.current()
	_check(Net.instance().next_map == config.first_map(), "開房後：地圖先選 net_config 的第一張")
	var maps: PackedStringArray = Net.maps()
	_check(maps.size() > 0 and maps[0] == config.first_map(), "地圖清單：第一個是預設的（%d 張）" % maps.size())
	var listed: NetConfig = NetConfig.new()                       # 不同資料夾的地圖排在一起、找不到的跳過、資料夾裡的接在後面
	listed.maps = ["res://examples/tag/levels/tag.tscn", "res://沒有這張.tscn", "res://examples/coop/levels/coop.tscn"]
	listed.maps_dir = "res://examples/coop/levels"
	var paths: PackedStringArray = listed.map_paths()
	_check(paths.size() >= 2 and paths[0] == "res://examples/tag/levels/tag.tscn" and paths[1] == "res://examples/coop/levels/coop.tscn" and paths.count("res://examples/coop/levels/coop.tscn") == 1, "地圖清單：不同資料夾的都列、找不到的跳過、不重複")
	listed.put_first("res://examples/coop/levels/coop.tscn")
	_check(listed.maps.size() == 3 and listed.maps[0] == "res://examples/coop/levels/coop.tscn" and listed.maps[1] == "res://examples/tag/levels/tag.tscn", "地圖清單：排到第一張，其他的留著")
	_check(Array(maps).all(func(path: String) -> bool: return not path.get_file().begins_with("_")), "地圖清單：_ 開頭的（測試暫存）不列")
	Net.choose_map(LEVEL)                                         # 主機在大廳選地圖
	Net.send("選好地圖了")
	await get_tree().create_timer(0.5).timeout
	Net.start_game()                                              # 不給路徑＝進大廳選的那張
	await Net.instance().game_started
	await get_tree().create_timer(0.3).timeout
	var level: Node = get_tree().current_scene
	_check(level != null and level.scene_file_path == LEVEL, "主機進到關卡")
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	var mine: NetPlayer = spawner.get_player(1)
	var theirs: NetPlayer = spawner.get_player(client_id)
	_check(mine != null and theirs != null, "兩個人的角色都生出來了")
	_check(mine != null and mine.is_me() and theirs != null and not theirs.is_me(), "is_me() 對")
	_check(mine != null and mine.is_in_group("local_player") and not theirs.is_in_group("local_player"), "只有自己在 local_player")

	(level.get_node("Oxygen") as Stat).value = 42.0
	_check(theirs.freeze and not theirs.is_simulated() and mine.is_simulated(), "主機：客戶端的角色凍結（他自己算），自己的角色自己算")
	theirs.role = "鬼"
	theirs.teleport(Vector2(300, 200))
	Net.send("設定好了")

	await _wait(func() -> bool: return theirs.global_position.x > 330.0, 6.0)
	_check(theirs.global_position.x > 330.0, "客戶端按右：主機上他的角色往右走（輸入有送到主機）")
	_check(float((theirs.get_node("MoveSync") as NetSync).get("_last_stamp")) > 0.0, "主機：客戶端傳來的位置有附 stamp")
	_check(absf(mine.global_position.x - spawner.to_global(Vector2(-60, 0)).x) < 2.0, "主機沒按：自己的角色沒動")

	var zone: Zone = level.get_node("Zone") as Zone
	var button: Interactable = level.get_node("Button") as Interactable
	var pressed_by: Array = []
	button.completed.connect(func(by: Array) -> void: pressed_by.append_array(by))
	mine.teleport(zone.global_position)
	theirs.teleport(button.global_position)
	Net.send("去按")
	await _wait(func() -> bool: return not pressed_by.is_empty() and zone.count == 1, 6.0)
	_check(zone.count == 1, "Zone：站進去，主機算到 1 個人")
	_check(pressed_by == [client_id], "Interactable：客戶端按 E，主機判定完成、知道是誰按的")

	await get_tree().create_timer(0.3).timeout
	(level.get_node("NetRound") as NetRound).end_round("測試結束")

	await _wait(func() -> bool: return not _client_report.is_empty(), 8.0)
	_check(not _client_report.is_empty(), "收到客戶端的測試結果")
	if not _client_report.is_empty():
		_passes += int(_client_report["passes"])
		for fail: String in _client_report["fails"]:
			_fails.append("（客戶端）" + fail)
	await _wait(func() -> bool: return not OS.is_process_running(_client_pid), 5.0)
	_finish()


func _offline_checks() -> void:
	_check(not Net.is_online(), "還沒連線：is_online() 是 false")
	_check(Net.is_host() and Net.my_id() == 1, "還沒連線：自己就是主機（編號 1）")
	var solo: Array[int] = Net.game_player_ids()
	_check(solo.size() == 1 and solo[0] == 1, "還沒連線：這一局只有自己")
	var sync: NetSync = NetSync.new()
	sync.every_frame = ["position", "Body:modulate"]
	sync.on_change = ["role"]
	var config: SceneReplicationConfig = sync.replication_config
	_check(config.get_properties().size() == 3, "NetSync：三個屬性都加進同步設定")
	_check(config.property_get_replication_mode(NodePath(".:position")) == SceneReplicationConfig.REPLICATION_MODE_ALWAYS, "NetSync：每幀傳＝ALWAYS")
	_check(config.property_get_replication_mode(NodePath(".:role")) == SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE, "NetSync：變了才傳＝ON_CHANGE")
	_check(config.has_property(NodePath("Body:modulate")), "NetSync：子節點:屬性")
	sync.replication_interval = 1.0 / 30.0                        # 平順：畫面晚 1.5 次傳送（0.05 秒）
	sync.record(Vector2(0, 0), 1.0)
	sync.record(Vector2(30, 0), 1.0 + 1.0 / 30.0)
	_check(sync.shown_position(1.0 + 1.0 / 30.0).distance_to(Vector2(0, 0)) < 0.01 and sync.shown_position(1.0 + 2.0 / 30.0).distance_to(Vector2(15, 0)) < 0.5, "NetSync 平順：在收到的兩個位置中間補（晚一點點）")
	sync.record(Vector2(600, 0), 1.1)
	_check(sync.shown_position(1.1) == Vector2(600, 0), "NetSync 平順：跳很遠（傳送門、重生）直接跳過去")
	_check(_jitter_steps() < 2.5, "NetSync 平順：Wi-Fi 時快時慢（0～40 毫秒），畫面還是平均地走（最大一步／平均一步＝%.1f）" % _jitter_steps())
	var spike: Array = _spike_steps()
	_check(spike[0] < 1.5 and spike[1] == 0, "NetSync 平順：物理幀的位置＋stamp，Wi-Fi 卡 0.12 秒也不停住（最大一步／平均一步＝%.2f、停住 %d 幀）" % spike)
	_check(Net.ping() == -1 and Net.instance().get("_ui") != null and not (Net.instance().get("_ui") as NetOverlay).stats_text().contains("Ping"), "右上角：沒連線只顯示幀數")
	sync.free()
	var stat: Stat = Stat.new()
	add_child(stat)
	var depleted: Array[bool] = [false]
	stat.depleted.connect(func() -> void: depleted[0] = true)
	stat.damage(250)
	_check(stat.value == 0.0 and depleted[0], "Stat：扣到底停在 0、發 depleted")
	stat.heal(30)
	_check(stat.value == 30.0, "Stat：heal 加回來")
	stat.free()
	var events_before: int = _events.size()
	Net.send("單機事件", {"a": 1})
	_check(_events.size() == events_before + 1 and _events[-1]["from"] == 1, "沒連線時 Net.send 自己收得到")
	_check(ResourceLoader.exists(Net.LOBBY_SCENE), "大廳場景存在")


# ---------------------------------------------------------
# 客戶端
# ---------------------------------------------------------

func _client() -> void:
	print("[連線測試] 客戶端")
	Net.instance().set_my_name("測試客戶端", false)
	var finder: RoomFinder = RoomFinder.new()
	add_child(finder)
	_check(finder.start_listening(), "找房間：開始聽")
	await _wait(func() -> bool: return _find_room(finder) != {}, 6.0)
	var room: Dictionary = _find_room(finder)
	_check(not room.is_empty(), "找房間：聽到主機的廣播")
	var address: String = "%s:%d" % [room.get("ip", "127.0.0.1"), room.get("port", PORT)]
	if room.is_empty():
		address = "127.0.0.1:%d" % PORT
	finder.stop_listening()
	_check(Net.join(address) == OK, "加入 " + address)
	await _wait(func() -> bool: return Net.is_online() and Net.instance().players.size() == 2, 10.0)
	_check(Net.is_online() and not Net.is_host(), "加入後：連線中、不是主機")
	_check(Net.player_name(1) == "測試主機", "看得到主機的名字")
	Net.send("哈囉", {"x": 1})
	await _wait(func() -> bool: return _has_event("主機事件", 1), 5.0)
	_check(_has_event("主機事件", 1), "收到主機的事件")
	var self_echo: bool = _has_event("哈囉", Net.my_id())
	_check(self_echo, "自己發的事件，自己也收到（經過主機轉回來）")
	await _wait(func() -> bool: return _has_event("選好地圖了", 1), 5.0)
	_check(Net.instance().next_map == LEVEL, "主機在大廳選的地圖，客戶端也知道（大廳會顯示）")

	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	_check(level != null and level.scene_file_path == LEVEL, "客戶端跟著進到關卡")
	_check((level.get_node("HostOnly") as Node).process_mode == Node.PROCESS_MODE_DISABLED, "HostOnly：客戶端不跑")
	var oxygen: Stat = level.get_node("Oxygen") as Stat
	await _wait(func() -> bool: return oxygen.value == 100.0, 3.0)
	_check(oxygen.value == 100.0, "載完之前主機就設好的值（Stat 一開始 100）也收得到")
	await _wait(func() -> bool: return _has_event("設定好了", 1), 5.0)
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	await _wait(func() -> bool: return spawner.get_player(Net.my_id()) != null and spawner.get_player(1) != null, 5.0)
	var mine: NetPlayer = spawner.get_player(Net.my_id())
	_check(mine != null and spawner.get_player(1) != null, "客戶端也看得到兩個角色")
	if mine == null:
		_report()
		return
	_check(mine.is_me() and mine.is_in_group("local_player"), "客戶端：自己的角色 is_me()")
	_check(not mine.freeze and mine.is_simulated() and not spawner.get_player(1).is_simulated() and spawner.get_player(1).freeze, "客戶端：自己的角色自己算（不凍結）、別人的凍結只顯示")
	await _wait(func() -> bool: return mine.role == "鬼" and (level.get_node("Oxygen") as Stat).value == 42.0 and mine.global_position.distance_to(Vector2(300, 200)) < 40.0, 5.0)
	_check(mine.role == "鬼", "主機設的 role 同步過來")
	_check((level.get_node("Oxygen") as Stat).value == 42.0, "主機改的 Stat 同步過來")
	_check(mine.global_position.distance_to(Vector2(300, 200)) < 40.0, "主機改的位置同步過來")
	var host_sync: NetSync = spawner.get_player(1).get_node_or_null("MoveSync") as NetSync
	_check(host_sync != null and not host_sync.get("_snapshots").is_empty(), "客戶端：收到主機角色的位置，平順在補")
	_check(host_sync != null and float(host_sync.get("_last_stamp")) > 0.0, "客戶端：主機的位置有附 stamp（照傳的時間排）")
	_check((mine.get_node("MoveSync") as NetSync).get("_snapshots").is_empty(), "客戶端：自己的角色不用等主機的位置")
	var overlay: NetOverlay = Net.instance().get("_ui") as NetOverlay
	_check(Net.ping() >= 0 and overlay.stats_text().begins_with("Ping ") and overlay.stats_text().contains("FPS"), "客戶端：右上角有 Ping 和幀數（%s）" % overlay.stats_text())
	Input.action_press(&"move_right")
	for i: int in 3:
		await get_tree().physics_frame
	_check(mine.linear_velocity.x > 0.0, "客戶端：按右，自己的角色馬上動（不用等主機）")
	var ended: Array[String] = [""]
	(level.get_node("NetRound") as NetRound).round_ended.connect(func(message: String) -> void: ended[0] = message)
	var pressed_by: Array = []
	(level.get_node("Button") as Interactable).completed.connect(func(by: Array) -> void: pressed_by.append_array(by))
	await _wait(func() -> bool: return _has_event("去按", 1), 8.0)
	await _wait(func() -> bool: return mine.global_position.x > 330.0, 2.0)          # 位置是每幀傳（不保證順序），可能比事件晚一點到
	_check(mine.global_position.x > 330.0, "按右之後，自己的角色往右")
	Input.action_release(&"move_right")
	Input.action_press(&"interact")
	await _wait(func() -> bool: return not pressed_by.is_empty() and (level.get_node("Zone") as Zone).count == 1, 6.0)
	Input.action_release(&"interact")
	_check(pressed_by == [Net.my_id()], "Interactable：客戶端也收到 completed（是我按的）")
	_check((level.get_node("Zone") as Zone).count == 1, "Zone：客戶端看到的人數也是 1")
	await _wait(func() -> bool: return ended[0] != "", 8.0)
	_check(ended[0] == "測試結束", "主機結束一局，客戶端收到 round_ended 和訊息")
	_report()


func _report() -> void:
	Net.send("客戶端結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


func _find_room(finder: RoomFinder) -> Dictionary:
	for id: String in finder.rooms:
		var room: Dictionary = finder.rooms[id]
		if int(room["port"]) == PORT:
			return room
	return {}


# ---------------------------------------------------------
# 小工具
# ---------------------------------------------------------

func _other_id() -> int:
	for id: int in Net.instance().players:
		if id != 1:
			return id
	return 0


func _has_event(event_name: String, from_id: int) -> bool:
	for item: Dictionary in _events:
		if item["name"] == event_name and item["from"] == from_id:
			if event_name == "客戶端結果":
				_client_report = item["data"]
			return true
	return false


func _wait(condition: Callable, seconds: float) -> void:
	var end: float = Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		if not _is_client:
			_has_event("客戶端結果", _other_id())
		await get_tree().process_frame


## 模擬不穩的網路：每 1/30 秒傳一次（每次走 10 像素），晚 0～40 毫秒才收到；畫面 144Hz。
## 回傳「最大的一步 ÷ 平均一步」（1＝完全平均；倒退算很大）
func _jitter_steps() -> float:
	var sync: NetSync = NetSync.new()
	sync.replication_interval = 1.0 / 30.0
	var lag: Array[float] = [0.0, 0.04, 0.01, 0.03, 0.0, 0.035, 0.02, 0.0, 0.04, 0.005]
	var sent: int = 0
	var arrived: float = 0.0
	var last_x: float = -1.0
	var steps: Array[float] = []
	for frame: int in 432:                                         # 3 秒
		var now: float = 1.0 + frame / 144.0
		while true:
			var at: float = maxf(1.0 + sent / 30.0 + lag[sent % lag.size()], arrived)
			if at > now:
				break
			arrived = at
			sync.record(Vector2(sent * 10.0, 0), at)
			sent += 1
		if sent == 0:
			continue
		var x: float = sync.shown_position(now).x
		if frame > 144 and last_x >= 0.0:                          # 前 1 秒讓它量網路
			steps.append(x - last_x if x >= last_x else 999.0)
		last_x = x
	sync.free()
	var total: float = 0.0
	for step: float in steps:
		total += minf(step, 50.0)
	return steps.max() / maxf(total / steps.size(), 0.001)


## 模擬物理物體：位置一秒變 60 次（每次 5 像素），畫面 144Hz、隔 1/30 秒以上就傳（附 stamp），
## 晚 0～40 毫秒收到，每 40 次卡一下（晚 0.12 秒，後面的跟著一起晚）。回傳 [最大一步÷平均一步, 停住幾幀]
func _spike_steps() -> Array:
	var sync: NetSync = NetSync.new()
	sync.replication_interval = 1.0 / 30.0
	var lag: Array[float] = [0.0, 0.04, 0.01, 0.03, 0.0, 0.035, 0.02, 0.0, 0.04, 0.005]
	var pending: Array[Array] = []
	var last_send: float = -1.0
	var sent: int = 0
	var arrived: float = 0.0
	var last_x: float = -1.0
	var steps: Array[float] = []
	var stalls: int = 0
	for frame: int in 144 * 6:
		var now: float = 1.0 + frame / 144.0
		var tick: int = int(floor(now * 60.0))
		if now - last_send >= 1.0 / 30.0 - 0.0001:
			last_send = now
			arrived = maxf(now + lag[sent % lag.size()] + (0.12 if sent % 40 == 39 else 0.0), arrived)
			pending.append([arrived, Vector2(tick * 5.0, 0), float(tick) / 60.0])
			sent += 1
		while not pending.is_empty() and float(pending[0][0]) <= now:
			var packet: Array = pending.pop_front()
			sync.record(packet[1], now, packet[2])
		if sync.get("_snapshots").is_empty():
			continue
		var x: float = sync.display_position(now, 1.0 / 144.0).x
		if frame > 144 and last_x >= 0.0:
			if x - last_x < 0.01:
				stalls += 1
			steps.append(maxf(x - last_x, 0.0))
		last_x = x
	sync.free()
	var total: float = 0.0
	for step: float in steps:
		total += step
	return [steps.max() / maxf(total / steps.size(), 0.001), stalls]


func _check(ok: bool, label: String) -> void:
	if ok:
		_passes += 1
		print("  PASS " + label)
	else:
		_fails.append(label)
		print("  FAIL " + label)


func _finish(error: String = "") -> void:
	if error != "":
		_fails.append(error)
	if _client_pid > 0 and OS.is_process_running(_client_pid):
		OS.kill(_client_pid)
	var who: String = "客戶端" if _is_client else "連線測試"
	if _fails.is_empty():
		print("[%s] 全部 PASS（%d 項）" % [who, _passes])
	else:
		print("[%s] %d 項 FAIL：" % [who, _fails.size()])
		for fail: String in _fails:
			print("  - " + fail)
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
