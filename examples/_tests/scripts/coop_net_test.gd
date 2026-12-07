extends Node
## 一起過關的連線測試：這個行程當主機，再開一個行程當客戶端。
##   godot --headless --path . res://examples/_tests/coop_net_test.tscn
## 測客戶端看到的跟主機一樣：壓力板開門、掉下去看不見再出現、全員到終點過關。

const LEVEL: String = "res://examples/coop/levels/coop.tscn"
const PORT: int = 17797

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
		await _host()


func _host() -> void:
	Net.instance().set_my_name("小魚", false)
	SceneManager.change_scene(Net.LOBBY_SCENE, 0.0)
	await get_tree().scene_changed
	_check(Net.host(PORT, 4) == OK, "開房")
	_client_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--log-file", ProjectSettings.globalize_path("user://coop_net_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://examples/_tests/coop_net_test.tscn", "--", "--client"])
	await _wait(func() -> bool: return Net.instance().players.size() == 2, 20.0)
	_check(Net.instance().players.size() == 2, "客戶端加入")
	Net.start_game(LEVEL)
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var net_round: NetRound = level.get_node("NetRound")
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.PLAYING, 6.0)
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner")
	var me: NetPlayer = spawner.get_player(1)
	var other: NetPlayer = null
	for child: Node in spawner.get_children():
		if child is NetPlayer and child != me:
			other = child
	_check(me != null and other != null, "兩個人都生出來了")
	if other == null:
		_finish()
		return

	other.teleport((level.get_node("Plate3") as Node2D).global_position + Vector2(0, -8))
	await _wait(func() -> bool: return (level.get_node("Gate2") as CoopGate).opened, 2.0)
	_check((level.get_node("Gate2") as CoopGate).opened, "客戶端的人站上壓力板：門打開")
	Net.send("門開了")

	var respawner: Respawner = level.get_node("Respawner")
	me.teleport(Vector2(400, 624))
	other.teleport(Vector2(2600, 700))
	await _wait(func() -> bool: return respawner.is_waiting(other), 2.0)
	_check(respawner.is_waiting(other), "客戶端的人掉下去：等復活")
	Net.send("死掉了")
	await _wait(func() -> bool: return not respawner.is_waiting(other), 4.0)
	_check(other.visible and other.global_position.y < me.global_position.y - 40.0, "復活在主機的人頭上")
	Net.send("復活了")
	await get_tree().create_timer(0.5).timeout

	var goal: Zone = level.get_node("Goal")
	me.teleport(goal.global_position + Vector2(-30, 0))
	other.teleport(goal.global_position + Vector2(30, 0))
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.ENDED, 3.0)
	_check(net_round.phase == NetRound.Phase.ENDED, "兩個人都到終點：過關")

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
	var net_round: NetRound = level.get_node("NetRound")
	var ended: Array[String] = [""]
	net_round.round_ended.connect(func(message: String) -> void: ended[0] = message)
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner")
	var mine: Callable = func() -> NetPlayer: return spawner.get_player(Net.my_id())   # 角色是主機生的，晚一點才到
	await _wait(func() -> bool: return _has_event("門開了"), 15.0)
	await _wait(func() -> bool: return (level.get_node("Gate2") as CoopGate).opened, 2.0)
	_check((level.get_node("Gate2") as CoopGate).opened, "客戶端也看到門打開")
	await _wait(func() -> bool: return _has_event("死掉了"), 5.0)
	await _wait(func() -> bool: return mine.call() != null and not mine.call().visible, 2.0)
	_check(mine.call() != null and not mine.call().visible, "客戶端：自己掉下去之後看不見")
	await _wait(func() -> bool: return _has_event("復活了"), 5.0)
	await _wait(func() -> bool: return mine.call() != null and mine.call().visible, 2.0)
	_check(mine.call() != null and mine.call().visible, "客戶端：復活之後又看得見")
	await _wait(func() -> bool: return ended[0] != "", 6.0)
	_check(ended[0] == "全員過關！", "客戶端看到過關（%s）" % ended[0])
	Net.send("客戶端結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


func _has_event(event_name: String) -> bool:
	for item: Dictionary in _events:
		if item["name"] == event_name:
			return true
	return false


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
	var who: String = "客戶端" if _is_client else "一起過關連線測試"
	print("[%s] %s" % [who, "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "%d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)]])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
