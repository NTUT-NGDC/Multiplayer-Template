extends Node
## 第二包積木的連線測試（主機＋客戶端）：計分、撿東西、彈跳板、傳送門。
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

	await _host_pickup(level, spawner, board, other)
	await _host_bounce_portal(level, spawner)
	board.set_score(1, 2)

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
	var after: Pickup = level.get_node("Pickup2") as Pickup
	spawner.get_player(1).teleport(after.global_position)
	await _physics(4)
	_check(not after.taken, "一局結束之後撿不到東西")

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
	var pickup: Pickup = level.get_node("Pickup") as Pickup
	var counts: Dictionary = {"picked": 0, "respawned": 0, "bounced": 0, "teleported": 0}
	pickup.picked.connect(func(_by: NetPlayer) -> void: counts["picked"] += 1)
	pickup.respawned.connect(func() -> void: counts["respawned"] += 1)
	(level.get_node("BouncePad") as BouncePad).bounced.connect(func(_body: Node2D) -> void: counts["bounced"] += 1)
	(level.get_node("PortalA") as Portal).teleported.connect(func(_body: Node2D) -> void: counts["teleported"] += 1)
	Net.send("客戶端加過了")

	await _wait(func() -> bool: return _events.has("撿完了"), 10.0)
	var pos: Vector2 = _events.get("撿完了", {}).get("pos", Vector2.ZERO)
	await _wait(func() -> bool: return pickup.global_position.distance_to(pos) < 1.0 and not pickup.taken, 2.0)
	_check(counts["picked"] == 2 and counts["respawned"] == 2, "客戶端也收到撿到 %d 次、重生 %d 次" % [counts["picked"], counts["respawned"]])
	_check(pickup.global_position.distance_to(pos) < 1.0 and not pickup.taken, "撿東西的位置、有沒有被撿走同步過來")
	await _wait(func() -> bool: return _events.has("彈過了"), 10.0)
	await _wait(func() -> bool: return counts["bounced"] == 2 and counts["teleported"] == 2, 2.0)
	_check(counts["bounced"] == 2 and counts["teleported"] == 2, "客戶端也收到彈跳 %d 次、傳送 %d 次（A 那邊；主機的、自己的各一次）" % [counts["bounced"], counts["teleported"]])

	await _wait(func() -> bool: return not ended.is_empty(), 5.0)
	_check(not ended.is_empty() and Net.player_name(1) in ended[0], "客戶端也看到誰贏了")
	await _wait(func() -> bool: return board.score_of(1) == 5, 2.0)
	_check(board.score_of(1) == 5, "最後的分數同步過來")
	Net.send("結果", {"passes": _passes, "fails": Array(_fails)})
	await get_tree().create_timer(0.5).timeout
	_finish()


## 撿東西：兩個人同時碰到只有一個拿到、加分、過一下在別的點重生
func _host_pickup(level: Node, spawner: PlayerSpawner, board: ScoreBoard, other: int) -> void:
	var pickup: Pickup = level.get_node("Pickup") as Pickup
	var picked: Array[NetPlayer] = []
	pickup.picked.connect(func(by: NetPlayer) -> void: picked.append(by))
	var home: Vector2 = pickup.global_position
	var total: int = board.score_of(1) + board.score_of(other)
	spawner.get_player(1).teleport(home)
	spawner.get_player(other).teleport(home + Vector2(4, 0))
	await _physics(4)
	_check(pickup.taken, "撿東西：碰到就撿走")
	_check(picked.size() == 1, "兩個人同時碰到，只有一個人拿到（%d）" % picked.size())
	_check(board.score_of(1) + board.score_of(other) == total + 1, "撿到的人加 1 分")
	var spots: Array[Vector2] = [home + Vector2(200, 0), home + Vector2(200, 150)]
	await _wait(func() -> bool: return not pickup.taken, 2.0)
	_check(not pickup.taken, "過 0.5 秒重生")
	_check(spots.has(pickup.global_position), "重生在底下的其中一個點（%s）" % pickup.global_position)
	await _physics(4)
	_check(picked.size() == 1, "人站在原地，換了位置的東西不會被撿")
	spawner.get_player(1).teleport(pickup.global_position)
	await _physics(4)
	_check(picked.size() == 2 and pickup.taken, "走到新位置又撿得到")
	await _wait(func() -> bool: return not pickup.taken, 2.0)
	_check(not pickup.taken and spots.has(pickup.global_position), "再重生一次，還是在其中一個點")
	board.set_score(other, 3)
	Net.send("撿完了", {"pos": pickup.global_position})


## 彈跳板、傳送門
func _host_bounce_portal(level: Node, spawner: PlayerSpawner) -> void:
	var me: NetPlayer = spawner.get_player(1)
	var pad: BouncePad = level.get_node("BouncePad") as BouncePad
	var bounced: Array[Node2D] = []
	pad.bounced.connect(func(body: Node2D) -> void: bounced.append(body))
	me.teleport(pad.global_position)
	await _physics(3)
	_check(bounced.size() == 1 and me.linear_velocity.y < -800.0, "彈跳板：往上彈（速度 %.0f）" % me.linear_velocity.y)
	await _physics(10)
	_check(bounced.size() == 1, "一下子不會一直彈（%d 次）" % bounced.size())

	var portal_a: Portal = level.get_node("PortalA") as Portal
	var portal_b: Portal = level.get_node("PortalB") as Portal
	var sent: Array[Node2D] = []
	portal_a.teleported.connect(func(body: Node2D) -> void: sent.append(body))
	portal_b.teleported.connect(func(body: Node2D) -> void: sent.append(body))
	me.teleport(portal_a.global_position)
	await _physics(4)
	_check(me.global_position.distance_to(portal_b.global_position) < 40.0, "傳送門：從 A 進去，B 出來")
	await get_tree().create_timer(0.5).timeout
	_check(sent.size() == 1 and me.global_position.distance_to(portal_b.global_position) < 40.0, "站在 B 上不會被傳回去（傳了 %d 次）" % sent.size())
	me.teleport(portal_b.global_position + Vector2(200, 0))
	await _physics(4)
	me.teleport(portal_b.global_position)
	await _physics(4)
	_check(sent.size() == 2 and me.global_position.distance_to(portal_a.global_position) < 40.0, "走出去再走進 B，回到 A")
	me.teleport(Vector2(400, 360))

	# 客戶端的角色：他那台算移動，所以是他那台彈、他那台傳送，再告訴主機
	var them: NetPlayer = spawner.get_player(_other_id())
	them.teleport(pad.global_position)
	await _wait(func() -> bool: return bounced.has(them), 3.0)
	_check(bounced.has(them) and bounced.size() == 2, "客戶端的角色踩到彈跳板：主機也收到 bounced（是他）")
	await get_tree().create_timer(0.3).timeout
	them.teleport(portal_a.global_position)
	await _wait(func() -> bool: return sent.has(them) and them.global_position.distance_to(portal_b.global_position) < 60.0, 3.0)
	_check(sent.has(them) and them.global_position.distance_to(portal_b.global_position) < 60.0, "客戶端的角色進傳送門 A：主機看到他從 B 出來")
	them.teleport(Vector2(460, 360))
	Net.send("彈過了")


func _physics(frames: int) -> void:
	for i: int in frames:
		await get_tree().physics_frame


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
