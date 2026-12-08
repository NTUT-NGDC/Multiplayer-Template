extends Node
## 鬼抓人的衝刺、門、炸彈、幽靈、寒氣測試：主機（有 2P）＋客戶端＝3 個人，用炸彈規則玩。
##   godot --headless --path . res://examples/_tests/tag_extras_test.tscn
## 主機這邊用模擬按鍵操作 1P（WASD、空白、E）和 2P（方向鍵、右 Ctrl、Enter）。

const LEVEL: String = "res://examples/tag/levels/tag.tscn"
const PORT: int = 17797

var _is_client: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _events: Array[Dictionary] = []


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	Net.instance().local_guest = not _is_client
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	get_tree().create_timer(90.0).timeout.connect(func() -> void: _finish("超過 90 秒，測試卡住了"))
	Net.instance().event.connect(func(event_name: String, data: Dictionary, from_id: int) -> void:
		_events.append({"name": event_name, "data": data, "from": from_id}))
	await get_tree().process_frame
	if _is_client:
		await _client()
	else:
		await _offline()
		await _host()


## 單機（F6）：出生點、假人
func _offline() -> void:
	SceneManager.change_scene(LEVEL, 0.0)
	await get_tree().scene_changed
	var level: Node = get_tree().current_scene
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	await _wait(func() -> bool: return spawner.get_player(-1) != null, 2.0)
	await get_tree().physics_frame
	var p1: NetPlayer = spawner.get_player(1)
	var p2: NetPlayer = spawner.get_player(-1)
	_check(p1 != null and p1.global_position.distance_to(spawner.get_node("Spawn1").global_position) < 2.0
		and p2 != null and p2.global_position.distance_to(spawner.get_node("Spawn2").global_position) < 2.0, "1P、2P 生在關卡設定的出生點 1、2（不是中間）")
	var dummies: Array[NetPlayer] = []
	for child: Node in spawner.get_children():
		if child is NetPlayer and Net.is_dummy((child as NetPlayer).peer_id):
			dummies.append(child)
	_check(dummies.size() == spawner.test_dummies and spawner.test_dummies == 3, "單機有 3 個假人")
	_check(dummies.size() > 0 and Net.player_name(dummies[0].peer_id) == "假人 1" and not dummies[0].is_me(), "假人叫「假人 1」，不是這台電腦在操作的")
	_check(dummies.size() > 0 and dummies[0].global_position.distance_to(spawner.get_node("Spawn3").global_position) < 2.0, "假人從出生點 3 開始排（1、2 留給 1P、2P）")
	await get_tree().create_timer(0.5).timeout
	_check(dummies.size() > 0 and dummies[0].input.move == Vector2.ZERO, "假人不會動")


func _host() -> void:
	Net.instance().set_my_name("小魚", false)
	SceneManager.change_scene(Net.LOBBY_SCENE, 0.0)
	await get_tree().scene_changed
	_check(Net.host(PORT, 8) == OK, "開房（主機帶 2P）")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://tag_extras_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://examples/_tests/tag_extras_test.tscn", "--", "--client"]
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	await _wait(func() -> bool: return Net.instance().players.size() == 3, 20.0)
	_check(Net.instance().players.size() == 3, "客戶端加入：3 個人")
	Net.start_game(LEVEL)
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var rules: TagRules = level.get_node("TagRules") as TagRules
	rules.mode = 2                                                # 炸彈規則（開始前改）
	rules.bomb_fuse = 60.0
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.PLAYING, 6.0)
	await get_tree().physics_frame
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	var p1: TagPlayer = spawner.get_player(1) as TagPlayer
	var p2: TagPlayer = spawner.get_player(-1) as TagPlayer
	var other: TagPlayer = null
	for child: Node in spawner.get_children():
		if child is TagPlayer and absi((child as TagPlayer).peer_id) != 1:
			other = child
	var count: int = 0
	for child: Node in spawner.get_children():
		if child is NetPlayer:
			count += 1
	_check(count == 3, "連線時沒有假人（只有 3 個真的玩家）")
	var bombs: int = 0
	for player: TagPlayer in [p1, p2, other]:
		if player.role == TagRules.BOMB:
			bombs += 1
	_check(bombs == 1, "炸彈規則：3 個人裡 1 個拿炸彈")
	await _wait(func() -> bool: return rules.fuse_shown > 50, 1.0)
	_check(rules.fuse_shown > 50, "炸彈倒數有在跑（%d 秒）" % rules.fuse_shown)

	# ---- 衝刺 ----
	for player: TagPlayer in [p1, p2, other]:
		rules._set_role(player, "")
	other.teleport(Vector2(150, 620))
	p2.teleport(Vector2(150, 120))
	p1.teleport(Vector2(380, 360))
	await get_tree().create_timer(0.2).timeout
	await _press(KEY_D)
	var dashes: int = p1.dash_count
	await _press(KEY_SPACE)
	await get_tree().physics_frame
	_check(p1.dash_count == dashes + 1 and p1.linear_velocity.x > 600.0, "按空白鍵：1P 往右衝刺（速度 %d）" % int(p1.linear_velocity.x))
	await _release(KEY_SPACE)
	await _release(KEY_D)
	await get_tree().create_timer(0.3).timeout
	await _press(KEY_SPACE)
	await _release(KEY_SPACE)
	_check(p1.dash_count == dashes + 1, "冷卻中再按不會衝")

	# ---- 炸彈：要衝刺撞到才傳 ----
	await get_tree().create_timer(1.8).timeout                    # 等冷卻
	p1.teleport(Vector2(380, 360))
	p2.teleport(Vector2(418, 360))
	rules._set_role(p1, TagRules.BOMB)
	rules._cooldown[p1.peer_id] = 0.0
	await get_tree().create_timer(0.4).timeout
	_check(p1.role == TagRules.BOMB and p2.role == "", "只是碰到，炸彈不會傳出去")
	_check(p1.dash_cd == rules.bomb_dash_cooldown, "拿炸彈的人衝刺冷卻比較短（%.1f 秒）" % p1.dash_cd)
	await _press(KEY_D)
	await _press(KEY_SPACE)
	await _release(KEY_SPACE)
	await _wait(func() -> bool: return p2.role == TagRules.BOMB, 1.0)
	await get_tree().create_timer(0.2).timeout
	await _release(KEY_D)
	_check(p2.role == TagRules.BOMB and p1.role == "", "衝刺撞到：炸彈傳給 2P")
	_check(_has_event("抓到"), "發出「抓到」事件（bomb＝true）")
	_check(p1.global_position.x > p2.global_position.x + 20.0 and absf(p2.global_position.x - 418.0) < 15.0, "衝刺穿過人：1P 到了 2P 另一邊，2P 沒被推走")
	_check(p1.collision_layer == 4 and p2.collision_layer == 4 and p1.collision_mask & 4 == 0, "衝完恢復：跟人是擠開（不硬撞）")
	p2.teleport(Vector2(541, 360))                                # 貼著小屋左牆（x 560～576）
	p1.teleport(Vector2(530, 360))                                # 跟 2P 疊在一起
	for i: int in 30:
		await get_tree().physics_frame
	_check(p2.global_position.x < 545.0 and p1.global_position.x < 525.0, "疊在一起：慢慢分開，貼牆的人不會被擠穿牆（1P x＝%d、2P x＝%d）" % [int(p1.global_position.x), int(p2.global_position.x)])
	p1.teleport(Vector2(440, 360))
	await get_tree().create_timer(1.4).timeout                    # 等 1P 冷卻
	var behind: float = p2.global_position.x
	await _press(KEY_A)
	await _press(KEY_SPACE)
	await _release(KEY_SPACE)
	await get_tree().create_timer(0.3).timeout
	await _release(KEY_A)
	_check(p1.global_position.x < behind - 20.0 and p1.role == "" and p2.role == TagRules.BOMB, "沒拿炸彈的人衝刺穿過拿炸彈的人：閃到背後，炸彈沒傳過來")

	# ---- 爆炸、幽靈 ----
	rules._fuse = 0.05
	await _wait(func() -> bool: return p2.role == TagRules.OUT, 1.0)
	_check(p2.role == TagRules.OUT and _has_event("爆炸"), "倒數到 0：拿炸彈的 2P 爆炸出局")
	_check(net_round.phase == NetRound.Phase.PLAYING, "還剩 2 個人，繼續玩")
	_check(p2.collision_layer == 0 and p2.collision_mask == 0 and p2.visible, "幽靈什麼都不撞；主機這台有人出局，看得到幽靈")
	p2.teleport(Vector2(530, 360))                                # 小屋左牆（x 560～576）外面
	await _press(KEY_RIGHT)
	await get_tree().create_timer(0.6).timeout
	await _release(KEY_RIGHT)
	_check(p2.global_position.x > 590.0, "幽靈往右飄：穿過小屋的牆（x＝%d）" % int(p2.global_position.x))
	p2.teleport(Vector2(70, 360))
	await _press(KEY_LEFT)
	await get_tree().create_timer(0.6).timeout
	_check(p2.global_position.x >= 33.0 and p2.global_position.x < 42.0, "幽靈往左飄：停在外牆裡面，飄不出場地（x＝%d）" % int(p2.global_position.x))
	await _release(KEY_LEFT)
	await _wait(func() -> bool: return rules.fuse_shown < 0, 0.5)
	_check(rules.fuse_shown < 0, "休息中：顯示下一顆炸彈倒數（%d）" % rules.fuse_shown)
	await _wait(func() -> bool: return p1.role == TagRules.BOMB or other.role == TagRules.BOMB, 4.0)
	_check(p1.role == TagRules.BOMB or other.role == TagRules.BOMB, "休息完，活著的人裡再抽一個拿炸彈")
	rules._fuse = 60.0
	for player: TagPlayer in [p1, other]:
		rules._set_role(player, "")

	# ---- 寒氣 ----
	other.teleport(Vector2(150, 620))
	p2.teleport(Vector2(170, 600))
	await get_tree().create_timer(0.2).timeout
	await _press(KEY_CTRL, KEY_LOCATION_RIGHT)
	await _release(KEY_CTRL, KEY_LOCATION_RIGHT)
	await _wait(func() -> bool: return other.slowed, 1.0)
	_check(_count_events("寒氣") == 1 and other.slowed, "2P（幽靈）按右 Ctrl 放寒氣：圈裡的人變慢")
	var frost: FrostCaster = level.get_node("Frost") as FrostCaster
	_check(frost.cooldown_left(-1) > 9.0, "寒氣冷卻 10 秒")
	await _press(KEY_CTRL, KEY_LOCATION_RIGHT)
	await _release(KEY_CTRL, KEY_LOCATION_RIGHT)
	await get_tree().create_timer(0.2).timeout
	_check(_count_events("寒氣") == 1, "冷卻中再按不會放")

	# ---- 門 ----
	var door: TagDoor = level.get_node("DoorHut") as TagDoor
	p1.teleport(Vector2(640, 262))
	await get_tree().create_timer(0.2).timeout
	_check(door.state == TagDoor.State.OPEN, "門一開始開著")
	await _tap(KEY_E)
	_check(door.state == TagDoor.State.CLOSED, "按一下 E：關門")
	await _tap(KEY_E)
	_check(door.state == TagDoor.State.OPEN, "再按一下：開門")
	await _tap(KEY_E)
	await _press(KEY_E)
	await get_tree().create_timer(0.8).timeout
	_check(door.state == TagDoor.State.CLOSED and door.progress > 0.2, "長按中：封門進度條在跑（%.0f%%）" % (door.progress * 100.0))
	await get_tree().create_timer(0.9).timeout
	_check(door.state == TagDoor.State.SEALED, "長按 1.5 秒：封住")
	await _release(KEY_E)
	await _tap(KEY_E)
	await _tap(KEY_E)
	_check(door.state == TagDoor.State.SEALED and door.kicks == 1, "連按太快：只算踹 1 下")
	for i: int in 2:
		await get_tree().create_timer(0.55).timeout
		await _tap(KEY_E)
	_check(door.state == TagDoor.State.OPEN, "踹 3 下：門開了")
	await _tap(KEY_E)
	await _press(KEY_E)
	await get_tree().create_timer(1.8).timeout
	await _release(KEY_E)
	_check(door.state == TagDoor.State.CLOSED, "剛踹開的門 5 秒內封不起來")
	door.set_state(TagDoor.State.SEALED)
	door._seal_left = 0.1
	await get_tree().create_timer(0.3).timeout
	_check(door.state == TagDoor.State.CLOSED, "封住一陣子自己鬆開，變回關著")
	await _tap(KEY_E)
	p1.teleport(Vector2(640, 298))                                 # 站在門口
	await get_tree().create_timer(0.1).timeout
	await _tap(KEY_E)
	_check(door.state == TagDoor.State.OPEN, "門口有人站著：關不起來")
	p1.teleport(Vector2(400, 500))
	p2.teleport(Vector2(640, 262))
	await get_tree().create_timer(0.1).timeout
	await _tap(KEY_ENTER)
	_check(door.state == TagDoor.State.OPEN, "幽靈按 Enter：門不理他")
	door.set_state(TagDoor.State.SEALED)
	Net.send("門測完", {})

	# ---- 剩 1 人贏 ----
	var ended: Array[String] = [""]
	net_round.round_ended.connect(func(message: String) -> void: ended[0] = message)
	rules._set_role(other, TagRules.BOMB)
	rules._fuse = 0.05
	await _wait(func() -> bool: return ended[0] != "", 2.0)
	_check(other.role == TagRules.OUT and ended[0].contains("小魚 活到最後"), "炸到剩 1 個人：他贏了（" + ended[0] + "）")

	await _wait(func() -> bool: return _has_event("客戶端結果"), 8.0)
	for item: Dictionary in _events:
		if item["name"] == "客戶端結果":
			_passes += int(item["data"]["passes"])
			for fail: String in item["data"]["fails"]:
				_fails.append("（客戶端）" + fail)
	_check(_has_event("客戶端結果"), "收到客戶端的結果")
	_finish()


func _client() -> void:
	Net.instance().set_my_name("阿貓", false)
	_check(Net.join("127.0.0.1:%d" % PORT) == OK, "加入")
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	await _wait(func() -> bool: return _has_event("爆炸"), 30.0)
	_check(_has_event("爆炸"), "客戶端也收到「爆炸」")
	await get_tree().create_timer(0.3).timeout
	var ghost: TagPlayer = (level.get_node("PlayerSpawner") as PlayerSpawner).get_player(-1) as TagPlayer
	_check(ghost != null and ghost.role == TagRules.OUT and not ghost.visible, "客戶端還活著：看不到幽靈")
	var rules: TagRules = level.get_node("TagRules") as TagRules
	_check(rules.fuse_shown != 0, "炸彈倒數同步到客戶端（%d）" % rules.fuse_shown)
	await _wait(func() -> bool: return _has_event("門測完"), 30.0)
	_check(_has_event("寒氣"), "客戶端也收到「寒氣」（畫藍圈）")
	await get_tree().create_timer(0.3).timeout
	var door: TagDoor = level.get_node("DoorHut") as TagDoor
	_check(door.state == TagDoor.State.SEALED, "門的狀態同步到客戶端（封住）")
	Net.send("客戶端結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


func _tap(key: Key) -> void:
	await _press(key)
	await get_tree().physics_frame
	await _release(key)
	await get_tree().physics_frame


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
	return _count_events(event_name) > 0


func _count_events(event_name: String) -> int:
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
	var who: String = "客戶端" if _is_client else "鬼抓人進階測試"
	print("[%s] %s" % [who, "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "%d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)]])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
