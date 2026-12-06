extends Node
## 下一局加入的測試：主機一個人先開始玩，客戶端這時才加入（留在大廳等），
## 主機按「再玩一次」後客戶端一起進去。客戶端在等的時候不能出現找不到節點的錯誤。
##   godot --headless --path . res://addons/ngdc_net/tests/late_join_test.tscn

const LEVEL: String = "res://addons/ngdc_net/tests/net_test_level.tscn"
const PORT: int = 17797

var _is_client: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _report: Dictionary = {}


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	get_tree().create_timer(45.0).timeout.connect(func() -> void: _finish("超過 45 秒，測試卡住了"))
	Net.instance().event.connect(func(event_name: String, data: Dictionary, _from: int) -> void:
		if event_name == "結果":
			_report = data)
	await get_tree().process_frame
	if _is_client:
		await _client()
	else:
		await _host()


func _host() -> void:
	_check(Net.host(PORT, 4) == OK, "開房")
	Net.start_game(LEVEL)                                          # 一個人先開始
	await Net.instance().game_started
	_check(Net.instance().playing, "遊戲中")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://late_join_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://addons/ngdc_net/tests/late_join_test.tscn", "--", "--client"]
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	await _wait(func() -> bool: return Net.instance().players.size() == 2, 20.0)
	_check(Net.instance().players.size() == 2, "遊戲中有人加入")
	var spawner: PlayerSpawner = get_tree().current_scene.get_node("PlayerSpawner") as PlayerSpawner
	await get_tree().create_timer(2.0).timeout                    # 讓客戶端在大廳等一下，看會不會收到不該收的東西
	_check(spawner.get_player(_other_id()) == null, "這一局沒有幫新來的人生角色")
	Net.start_game(LEVEL)                                          # 再玩一次
	await Net.instance().game_started
	await get_tree().create_timer(0.5).timeout
	spawner = get_tree().current_scene.get_node("PlayerSpawner") as PlayerSpawner
	_check(spawner.get_player(1) != null and spawner.get_player(_other_id()) != null, "下一局兩個人都有角色")
	await _wait(func() -> bool: return not _report.is_empty(), 8.0)
	_check(not _report.is_empty(), "收到客戶端結果")
	if not _report.is_empty():
		_passes += int(_report["passes"])
		for fail: String in _report["fails"]:
			_fails.append("（客戶端）" + fail)
	_finish()


func _client() -> void:
	_check(Net.join("127.0.0.1:%d" % PORT) == OK, "加入")
	await _wait(func() -> bool: return Net.is_online() and Net.instance().players.size() == 2, 10.0)
	_check(Net.instance().playing, "加入時知道房間在遊戲中")
	_check(get_tree().current_scene == null or get_tree().current_scene.scene_file_path != LEVEL, "等下一局時不會被拉進關卡")
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	_check(level != null and level.scene_file_path == LEVEL, "下一局一起進去")
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	await _wait(func() -> bool: return spawner.get_player(1) != null and spawner.get_player(Net.my_id()) != null, 5.0)
	_check(spawner.get_player(1) != null and spawner.get_player(Net.my_id()) != null, "客戶端看到兩個角色")
	Net.send("結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


func _other_id() -> int:
	for id: int in Net.instance().players:
		if id != 1:
			return id
	return 0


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
	print("[%s] %s" % ["客戶端" if _is_client else "下一局加入測試", "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "FAIL：" + "、".join(_fails)])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
