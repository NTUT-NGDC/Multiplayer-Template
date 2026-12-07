extends Node
## 同一台電腦兩個人（2P）的測試：單機 2P、按鍵分開、F6 按 2P 的鍵加入、連線時兩台各兩人、人滿拒絕、離開一起走。
##   godot --headless --path . res://addons/ngdc_net/tests/guest_test.tscn

const LEVEL: String = "res://addons/ngdc_net/tests/net_test_level.tscn"
const PORT: int = 17827

var _is_client: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _events: Array[Dictionary] = []


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	Net.instance().event.connect(func(event_name: String, data: Dictionary, from_id: int) -> void:
		_events.append({"name": event_name, "data": data, "from": from_id}))
	await get_tree().process_frame
	if _is_client:
		await _client()
	else:
		await _offline()
		await _host()


# ---- 單機 ----

func _offline() -> void:
	Net.instance().set_my_name("小魚", false)
	_check(PlayerInput.local_action(&"move_up", 2) == &"p2_up" and PlayerInput.local_action(&"jump", 2) == &"", "2P 的動作對應：move_up → p2_up，沒有 2P 版的動作不讀")
	SceneManager.change_scene(LEVEL, 0.0)
	await get_tree().scene_changed
	var level: Node = get_tree().current_scene
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	await _wait(func() -> bool: return spawner.get_player(1) != null, 2.0)
	_check(spawner.get_player(-1) == null, "一開始只有一個人")
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.PLAYING, 6.0)
	var p1: NetPlayer = spawner.get_player(1)
	_check(p1.input.keyboard_slot() == 0, "只有一個人：WASD、方向鍵都能用")
	await _press(KEY_UP)
	_check(p1.input.move.y < 0.0, "只有一個人時方向鍵也能動")
	await _release(KEY_UP)
	await _press(KEY_RIGHT)
	_check(spawner.get_player(-1) == null and p1.input.move.x > 0.0, "一個人時按方向鍵不會冒出 2P")
	await _release(KEY_RIGHT)
	await _press(KEY_ENTER)                                       # 按 2P 的 Enter → 2P 加入
	await _wait(func() -> bool: return spawner.get_player(-1) != null, 2.0)
	var p2: NetPlayer = spawner.get_player(-1)
	_check(p2 != null, "單機按 Enter，2P 就加入")
	if p2 == null:
		_finish()
		return
	await _release(KEY_ENTER)
	await get_tree().physics_frame
	_check(p2.is_me() and p2.is_guest() and p1.is_me() and not p1.is_guest(), "1P、2P 都是這台電腦的，2P 是 guest")
	_check(Net.player_name(-1) == "小魚 2P", "2P 的名字是「小魚 2P」")
	_check(p1.input.keyboard_slot() == 1 and p2.input.keyboard_slot() == 2, "有 2P 之後：1P 用 WASD、2P 用方向鍵")
	await _press(KEY_UP)
	_check(p2.input.move.y < 0.0 and p1.input.move == Vector2.ZERO, "↑ 只動 2P")
	await _release(KEY_UP)
	await _press(KEY_W)
	_check(p1.input.move.y < 0.0 and p2.input.move == Vector2.ZERO, "W 只動 1P")
	await _release(KEY_W)
	var count: int = p2.input.action_count
	await _press(KEY_CTRL, KEY_LOCATION_LEFT)
	await _release(KEY_CTRL, KEY_LOCATION_LEFT)
	_check(p2.input.action_count == count, "左 Ctrl 不算 2P 的動作鍵")
	await _press(KEY_CTRL, KEY_LOCATION_RIGHT)
	_check(p2.input.action_count == count + 1 and p2.input.action_held, "右 Ctrl＝2P 的動作鍵")
	await _release(KEY_CTRL, KEY_LOCATION_RIGHT)
	await _press(KEY_ENTER)
	_check(p2.input.interact_held and not p1.input.interact_held, "Enter＝2P 的互動")
	await _release(KEY_ENTER)
	await _press(KEY_SPACE)
	_check(p1.input.action_held and not p2.input.action_held, "空白鍵只算 1P")
	await _release(KEY_SPACE)
	p1.teleport(Vector2(100, 100))
	p2.teleport(Vector2(300, 200))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var view: Node2D = get_tree().get_first_node_in_group("local_view") as Node2D
	_check(view != null and view.global_position.distance_to(Vector2(200, 150)) < 4.0, "LocalView 在兩個人中間（鏡頭跟它）")
	Net.remove_guest()
	await _wait(func() -> bool: return not is_instance_valid(p2) or p2.is_queued_for_deletion(), 1.0)
	_check(not is_instance_valid(p2) or p2.is_queued_for_deletion(), "移除 2P：角色不見")


# ---- 連線：主機（有 2P）＋客戶端（有 2P） ----

func _host() -> void:
	Net.instance().local_guest = true                             # 開房前就說要 2P
	SceneManager.change_scene(Net.LOBBY_SCENE, 0.0)
	await get_tree().scene_changed
	_check(Net.host(PORT, 4) == OK, "開房（最多 4 人）")
	_check(Net.instance().players.has(-1), "開房前要了 2P：開房後名單有主機的 2P")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://guest_test_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://addons/ngdc_net/tests/guest_test.tscn", "--", "--client"]
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	await _wait(func() -> bool: return Net.instance().players.size() == 4, 20.0)
	_check(Net.instance().players.size() == 4, "客戶端加入、也帶 2P：4 個人")
	var client_id: int = 0
	for id: int in Net.instance().players:
		if id > 1:
			client_id = id
	_check(Net.sort_ids(Net.instance().players.keys()) == [1, -1, client_id, -client_id], "名單順序：主機、主機 2P、客戶端、客戶端 2P")
	Net.start_game(LEVEL)
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	await get_tree().physics_frame
	_check(spawner.get_player(-1) != null and spawner.get_player(client_id) != null and spawner.get_player(-client_id) != null, "4 個角色都生出來")
	var guest: NetPlayer = spawner.get_player(-client_id)
	var client_main: NetPlayer = spawner.get_player(client_id)
	_check(guest.input.get_multiplayer_authority() == client_id, "客戶端 2P 的輸入由客戶端那台送")
	await _wait(func() -> bool: return guest.input.move.x > 0.5, 10.0)   # 客戶端會按著 →
	_check(guest.input.move.x > 0.5 and client_main.input.move == Vector2.ZERO, "客戶端按 →：主機收到的是客戶端 2P 在動，1P 沒動")
	_check(not guest.is_me() and spawner.get_player(-1).is_me(), "主機這邊：客戶端的 2P 不是我，自己的 2P 是我")

	await _wait(func() -> bool: return _has_event("客戶端放開"), 10.0)
	Net.send("拿掉2P")
	await _wait(func() -> bool: return not Net.instance().players.has(-client_id), 5.0)
	_check(not Net.instance().players.has(-client_id), "客戶端移除 2P → 名單少一個")
	await _wait(func() -> bool: return spawner.get_player(-client_id) == null, 2.0)
	_check(spawner.get_player(-client_id) == null, "客戶端 2P 的角色不見")
	Net.instance().set("_max_players", 3)
	Net.send("再加2P")
	await _wait(func() -> bool: return _has_event("2P被拒絕"), 5.0)
	_check(_has_event("2P被拒絕") and Net.instance().players.size() == 3, "人滿了：客戶端加 2P 被拒絕")
	Net.instance().set("_max_players", 4)
	Net.send("再加2P")
	await _wait(func() -> bool: return Net.instance().players.has(-client_id), 5.0)
	_check(Net.instance().players.has(-client_id) and not Net.instance().players[-client_id]["in_game"], "遊戲中加 2P：先在名單上，下一局才進去")
	Net.send("離開")
	await _wait(func() -> bool: return not Net.instance().players.has(client_id), 6.0)
	_check(not Net.instance().players.has(client_id) and not Net.instance().players.has(-client_id), "客戶端離開：他的 2P 一起走")

	await _wait(func() -> bool: return _has_event("客戶端結果"), 3.0)
	for item: Dictionary in _events:
		if item["name"] == "客戶端結果":
			_passes += int(item["data"]["passes"])
			for fail: String in item["data"]["fails"]:
				_fails.append("（客戶端）" + fail)
	_check(_has_event("客戶端結果"), "收到客戶端的結果")
	_finish()


func _client() -> void:
	Net.instance().set_my_name("阿貓", false)
	Net.instance().local_guest = true
	_check(Net.join("127.0.0.1:%d" % PORT) == OK, "加入")
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	var me: int = Net.my_id()
	await _wait(func() -> bool: return spawner.get_player(-me) != null, 3.0)
	var guest: NetPlayer = spawner.get_player(-me)
	_check(guest != null and guest.is_me() and guest.input.keyboard_slot() == 2, "客戶端：自己的 2P 用方向鍵")
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.PLAYING, 6.0)
	await _press(KEY_RIGHT)
	await get_tree().create_timer(1.0).timeout
	await _release(KEY_RIGHT)
	Net.send("客戶端放開")
	await _wait(func() -> bool: return _has_event("拿掉2P"), 5.0)
	Net.remove_guest()
	await _wait(func() -> bool: return _has_event("再加2P"), 5.0)
	Net.add_guest()
	await _wait(func() -> bool: return not Net.instance().local_guest, 3.0)
	_check(not Net.instance().local_guest, "人滿：客戶端知道 2P 被拒絕")
	Net.send("2P被拒絕")
	await _wait(func() -> bool: return _count_event("再加2P") >= 2, 5.0)
	Net.add_guest()
	await _wait(func() -> bool: return _has_event("離開"), 5.0)
	Net.send("客戶端結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.3).timeout
	Net.leave()
	await get_tree().create_timer(0.5).timeout
	_finish()


# ---- 小工具 ----

func _press(key: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	await _key(key, true, location)


func _release(key: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	await _key(key, false, location)


func _key(key: Key, pressed: bool, location: KeyLocation) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.location = location
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().physics_frame
	await get_tree().physics_frame


func _has_event(event_name: String) -> bool:
	return _count_event(event_name) > 0


func _count_event(event_name: String) -> int:
	var count: int = 0
	for item: Dictionary in _events:
		if item["name"] == event_name:
			count += 1
	return count


func _wait(condition: Callable, seconds: float) -> void:
	var end: float = Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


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
	var who: String = "客戶端" if _is_client else "2P 測試"
	print("[%s] %s" % [who, "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "%d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)]])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
