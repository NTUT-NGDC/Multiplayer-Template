extends Node
## 鬼抓人範例測試：這個行程當主機，再開一個行程當客戶端，真的玩一局。
##   godot --path . res://examples/_tests/tag_test.tscn            （有視窗：會截圖到 user://）
##   godot --headless --path . res://examples/_tests/tag_test.tscn
##   godot --headless --path . res://examples/_tests/tag_test.tscn -- --2p     （兩台各兩人＝4 人）
## 測：大廳顯示、抽鬼、抓到換人、事件、時間到的結算、客戶端看到同樣的結果。

const LEVEL: String = "res://examples/tag/levels/tag.tscn"
const PORT: int = 17787

var _is_client: bool = false
## 兩台都加 2P（4 個人）
var _two_p: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _events: Array[Dictionary] = []


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	_two_p = OS.get_cmdline_user_args().has("--2p")
	Net.instance().local_guest = _two_p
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
	_check(Net.host(PORT, 8) == OK, "開房")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://tag_test_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://examples/_tests/tag_test.tscn", "--", "--client"]
	if _two_p:
		args.append("--2p")
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	var total: int = 4 if _two_p else 2
	await _wait(func() -> bool: return Net.instance().players.size() == total, 20.0)
	_check(Net.instance().players.size() == total, "客戶端加入（%d 人）" % total)
	await get_tree().create_timer(0.5).timeout
	await _shot("tag_lobby.png")

	Net.start_game(LEVEL)
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	(level.get_node("TagRules") as TagRules).mode = 0             # 測「換人當鬼」（不管關卡現在存的是哪一種）
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	await _wait(func() -> bool: return net_round.phase == NetRound.Phase.PLAYING, 6.0)
	_check(net_round.phase == NetRound.Phase.PLAYING, "倒數完開始了")
	await get_tree().physics_frame
	var players: Array[NetPlayer] = []
	for child: Node in level.get_node("PlayerSpawner").get_children():
		if child is NetPlayer:
			players.append(child)
	var its: Array[NetPlayer] = players.filter(func(p: NetPlayer) -> bool: return p.role == TagRules.IT)
	_check(players.size() == total and its.size() == 1, "%d 個人裡抽出 1 個鬼" % total)
	if its.size() != 1:
		_finish()
		return
	var it: NetPlayer = its[0]
	var runner: NetPlayer = players[0] if players[0] != it else players[1]
	for other: NetPlayer in players:
		if other != it and other != runner:
			other.teleport(it.global_position + Vector2(0, 300))      # 4 人時其他人先站遠一點，不要被順便抓到
	await get_tree().create_timer(1.6).timeout                     # 等過了剛變鬼的冷卻
	await _shot("tag_play.png")
	runner.teleport(it.global_position + Vector2(38, 0))
	await get_tree().create_timer(0.3).timeout
	_check(runner.role == "" and it.role == TagRules.IT, "只是碰到不算抓到（要衝刺撞到）")
	(it as TagPlayer)._dash_left = 0.1                             # 主機直接讓鬼衝刺一下（按鍵在 tag_extras_test 測）
	await _wait(func() -> bool: return runner.role == TagRules.IT, 3.0)
	_check(runner.role == TagRules.IT and it.role == "", "鬼衝刺撞到人：被抓的人變鬼、原本的鬼變回人")
	await _wait(func() -> bool: return _has_event("抓到"), 2.0)
	_check(_has_event("抓到"), "發出「抓到」事件")
	var mover: TopDownMover = runner.get_node("Mover") as TopDownMover
	_check(mover.speed == (level.get_node("TagRules") as TagRules).it_speed, "變成鬼的人速度變成鬼的速度")

	# 客戶端的角色在他那台算：他按衝刺，主機也知道他在衝；寒氣打到他，他那台變慢
	var theirs: TagPlayer = spawner_player(level, func(p: NetPlayer) -> bool: return not p.is_simulated()) as TagPlayer
	theirs.teleport(Vector2(640, 360))
	var dashes: int = theirs.dash_count
	var seen_dash: Array[bool] = [false]
	Net.send("衝刺看看")
	await _wait(func() -> bool:
		seen_dash[0] = seen_dash[0] or theirs.is_dashing()
		return theirs.dash_count > dashes, 4.0)
	_check(theirs.dash_count > dashes and (seen_dash[0] or theirs.is_dashing()), "客戶端按空白鍵：他那台馬上衝，主機也知道他在衝刺（%d 次）" % (theirs.dash_count - dashes))
	await get_tree().create_timer(0.4).timeout
	Net.send("寒氣", {"by": 1, "x": theirs.global_position.x, "y": theirs.global_position.y})
	await _wait(func() -> bool: return theirs.slowed, 3.0)
	_check(theirs.slowed, "寒氣打到客戶端的角色：他那台變慢，主機也看到藍圈")

	net_round.time_left = 0.5
	var ended: Array[String] = [""]
	net_round.round_ended.connect(func(message: String) -> void: ended[0] = message)
	await _wait(func() -> bool: return ended[0] != "", 3.0)
	_check(ended[0].contains("當鬼最少"), "時間到：結算當鬼最少的人（" + ended[0].replace("\n", " / ") + "）")
	await get_tree().create_timer(0.5).timeout
	await _shot("tag_result.png")

	await _wait(func() -> bool: return _has_event("客戶端結果"), 6.0)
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
	_check(level.scene_file_path == LEVEL, "跟著進到鬼抓人")
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	var ended: Array[String] = [""]
	net_round.round_ended.connect(func(message: String) -> void: ended[0] = message)
	await _wait(func() -> bool: return _has_event("抓到"), 15.0)
	_check(_has_event("抓到"), "客戶端也收到「抓到」")
	var mine: TagPlayer = (level.get_node("PlayerSpawner") as PlayerSpawner).get_player(Net.my_id()) as TagPlayer
	var rules: TagRules = level.get_node("TagRules") as TagRules
	await _wait(func() -> bool: return _has_event("衝刺看看"), 10.0)
	var speed: float = rules.it_speed if mine.role == TagRules.IT else rules.runner_speed
	_check(is_equal_approx((mine.get_node("Mover") as TopDownMover).speed, speed), "主機設的速度同步到客戶端（%s：%d）" % [mine.role if mine.role != "" else "人", int(speed)])
	Input.action_press(&"move_right")
	Input.action_press(&"attack")
	for i: int in 3:
		await get_tree().physics_frame
	_check(mine.dash_count > 0 and mine.linear_velocity.x > 600.0, "客戶端按空白鍵：自己馬上衝刺（速度 %d）" % int(mine.linear_velocity.x))
	Input.action_release(&"attack")
	Input.action_release(&"move_right")
	var its: int = 0
	for child: Node in level.get_node("PlayerSpawner").get_children():
		if child is NetPlayer and (child as NetPlayer).role == TagRules.IT:
			its += 1
	_check(its == 1, "客戶端看到的鬼也只有 1 個")
	await _wait(func() -> bool: return ended[0] != "", 10.0)
	_check(ended[0].contains("當鬼最少"), "客戶端看到同樣的結算")
	Net.send("客戶端結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


## 找第一個符合條件的玩家
func spawner_player(level: Node, condition: Callable) -> NetPlayer:
	for child: Node in level.get_node("PlayerSpawner").get_children():
		if child is NetPlayer and condition.call(child):
			return child
	return null


func _shot(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://" + file)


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
	var who: String = "客戶端" if _is_client else "鬼抓人測試"
	print("[%s] %s" % [who, "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "%d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)]])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
