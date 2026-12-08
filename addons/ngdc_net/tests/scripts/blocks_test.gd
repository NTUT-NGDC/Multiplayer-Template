extends Node
## 第二包積木的連線測試（主機＋客戶端）：計分。
##   godot --headless --path . res://addons/ngdc_net/tests/blocks_test.tscn

const LEVEL: String = "res://addons/ngdc_net/tests/blocks_test_level.tscn"
const PORT: int = 17801

var _is_client: bool = false
var _fails: PackedStringArray = []
var _passes: int = 0
var _client_pid: int = -1
var _events: Dictionary = {}


func _ready() -> void:
	_is_client = OS.get_cmdline_user_args().has("--client")
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	get_tree().create_timer(45.0).timeout.connect(func() -> void: _finish("超過 45 秒，測試卡住了"))
	Net.instance().event.connect(func(event_name: String, data: Dictionary, _from: int) -> void:
		_events[event_name] = data)
	await get_tree().process_frame
	if _is_client:
		await _client()
	else:
		await _host()


func _host() -> void:
	_check(Net.host(PORT, 4) == OK, "開房")
	var args: PackedStringArray = ["--headless", "--log-file", ProjectSettings.globalize_path("user://blocks_client.log"), "--path", ProjectSettings.globalize_path("res://"), "res://addons/ngdc_net/tests/blocks_test.tscn", "--", "--client"]
	_client_pid = OS.create_process(OS.get_executable_path(), args)
	await _wait(func() -> bool: return Net.instance().players.size() == 2, 20.0)
	_check(Net.instance().players.size() == 2, "客戶端加入")
	Net.start_game(LEVEL)
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var spawner: PlayerSpawner = level.get_node("PlayerSpawner") as PlayerSpawner
	var other: int = _other_id()
	await _wait(func() -> bool: return spawner.get_player(other) != null, 5.0)
	var board: ScoreBoard = ScoreBoard.find(level)
	_check(board != null, "找得到計分板（ScoreBoard.find）")

	# 計分：加、扣、不會變負的、排行
	board.add(1, 2)
	board.add(spawner.get_player(other), 4)                        # 給角色也可以
	board.subtract(other)
	board.subtract(1, 5)
	board.add(1, 2)
	_check(board.score_of(1) == 2, "主機：加 2、扣 5（不會變負的）、再加 2 ＝ 2 分（%d）" % board.score_of(1))
	_check(board.score_of(other) == 3, "客戶端的角色：加 4、扣 1 ＝ 3 分（%d）" % board.score_of(other))
	_check(board.ranking() == [other, 1] and board.leader() == other, "排行：3 分的在前面")
	Net.send("看分數", {"other": other})
	await _wait(func() -> bool: return _events.has("客戶端加過了"), 8.0)
	await get_tree().create_timer(0.3).timeout
	_check(board.score_of(other) == 3, "客戶端自己加分不算（主機說了算）")

	# 到 5 分就贏
	var net_round: NetRound = level.get_node("NetRound") as NetRound
	var ended: Array[String] = []
	net_round.round_ended.connect(func(message: String) -> void: ended.append(message))
	board.add(1, 3)
	await get_tree().process_frame
	_check(net_round.phase == NetRound.Phase.ENDED, "有人到 5 分：這一局結束")
	_check(not ended.is_empty() and Net.player_name(1) in ended[0], "結果寫誰贏了（%s）" % ("" if ended.is_empty() else ended[0]))
	board.add(1, 1)
	_check(board.score_of(1) == 5, "結束之後不再算分")

	await _wait(func() -> bool: return _events.has("結果"), 8.0)
	_check(_events.has("結果"), "收到客戶端結果")
	if _events.has("結果"):
		_passes += int(_events["結果"]["passes"])
		for fail: String in _events["結果"]["fails"]:
			_fails.append("（客戶端）" + fail)
	_finish()


func _client() -> void:
	_check(Net.join("127.0.0.1:%d" % PORT) == OK, "加入")
	await Net.instance().game_started
	var level: Node = get_tree().current_scene
	var board: ScoreBoard = ScoreBoard.find(level)
	var changed: Dictionary = {}
	board.score_changed.connect(func(id: int, score: int) -> void: changed[id] = score)
	var ended: Array[String] = []
	(level.get_node("NetRound") as NetRound).round_ended.connect(func(message: String) -> void: ended.append(message))

	await _wait(func() -> bool: return _events.has("看分數"), 10.0)
	var me: int = Net.my_id()
	await _wait(func() -> bool: return board.score_of(me) == 3 and board.score_of(1) == 2, 3.0)
	_check(board.score_of(me) == 3 and board.score_of(1) == 2, "分數同步過來（我 %d、主機 %d）" % [board.score_of(me), board.score_of(1)])
	_check(changed.get(me, -1) == 3 and changed.get(1, -1) == 2, "收到 score_changed")
	await get_tree().process_frame
	var rows: Array[Label] = _row_names(board)
	_check(rows.size() == 2, "排行榜有 2 行（%d）" % rows.size())
	_check(rows.size() == 2 and rows[0].text.ends_with(board.me_suffix), "我分數高，排第一、後面有「（我）」（%s）" % ("" if rows.is_empty() else rows[0].text))
	board.add(me, 100)
	_check(board.score_of(me) == 3, "客戶端自己呼叫 add 沒用")
	Net.send("客戶端加過了")

	await _wait(func() -> bool: return not ended.is_empty(), 5.0)
	_check(not ended.is_empty() and Net.player_name(1) in ended[0], "客戶端也看到誰贏了")
	await _wait(func() -> bool: return board.score_of(1) == 5, 2.0)
	_check(board.score_of(1) == 5, "最後的分數同步過來")
	Net.send("結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


## 排行榜上顯示的名字（照畫面上的順序）
func _row_names(board: ScoreBoard) -> Array[Label]:
	var names: Array[Label] = []
	var template: Node = board.get_node("%一行")
	for row: Node in template.get_parent().get_children():
		if row != template and row.has_meta(&"score_row") and not row.is_queued_for_deletion():
			names.append(row.find_child("名字", true, false) as Label)
	return names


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
	print("[%s] %s" % ["客戶端" if _is_client else "積木第二包測試", "全部 PASS（%d 項）" % _passes if _fails.is_empty() else "FAIL：" + "、".join(_fails)])
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
