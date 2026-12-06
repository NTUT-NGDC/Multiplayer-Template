extends Node
## 人多的壓力測試：主機＋好幾個客戶端（都在這台電腦）一起玩鬼抓人，客戶端亂按方向。
## 量主機每幀花多久、每秒送出多少資料。
##   godot --headless --path . res://examples/_tests/load_test.tscn -- n=8 seconds=10

const LEVEL: String = "res://examples/tag/levels/tag.tscn"
const PORT: int = 17807

var _args: Dictionary = {}
var _pids: Array[int] = []


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		_args[parts[0]] = parts[1] if parts.size() > 1 else ""
	_run.call_deferred()


func _run() -> void:
	var placeholder: Node = Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	if _args.has("client"):
		await _client()
	else:
		await _host()


func _host() -> void:
	var n: int = int(_args.get("n", "8"))
	var seconds: float = float(_args.get("seconds", "10"))
	Net.host(PORT, n)
	for i: int in n - 1:
		_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://examples/_tests/load_test.tscn", "--", "--client"]))
	var end: float = Time.get_ticks_msec() + 40000.0
	while Net.instance().players.size() < n and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	print("[壓力測試] %d 人加入" % Net.instance().players.size())
	Net.start_game(LEVEL)
	await Net.instance().game_started
	var net_round: NetRound = get_tree().current_scene.get_node("NetRound") as NetRound
	while net_round.phase != NetRound.Phase.PLAYING:
		await get_tree().process_frame
	var enet: ENetConnection = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).host
	enet.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	enet.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)
	var worst: float = 0.0
	var total: float = 0.0
	var frames: int = 0
	var start: int = Time.get_ticks_usec()
	var last: int = start
	while Time.get_ticks_usec() - start < int(seconds * 1000000.0):
		await get_tree().physics_frame
		var now: int = Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		total += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		frames += 1
		last = now
	var sent: float = enet.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / seconds / 1024.0
	var received: float = enet.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) / seconds / 1024.0
	var players: int = get_tree().get_nodes_in_group("players").size()
	print("[壓力測試] %d 個玩家角色，%.0f 秒" % [players, seconds])
	print("  主機物理每幀平均 %.2f ms（60fps 的預算是 16.7 ms），最久兩幀間隔 %.1f ms" % [total / maxi(frames, 1), worst])
	print("  主機每秒送出 %.1f KB、收到 %.1f KB（每個客戶端約收 %.1f KB/s）" % [sent, received, sent / maxi(players - 1, 1)])
	for pid: int in _pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	Net.leave()
	get_tree().quit(0 if players == n else 1)


func _client() -> void:
	Net.instance().set_my_name("壓測%d" % (randi() % 1000), false)
	Net.join("127.0.0.1:%d" % PORT)
	var actions: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
	while true:
		for action: StringName in actions:
			Input.action_release(action)
		Input.action_press(actions.pick_random())
		await get_tree().create_timer(randf_range(0.3, 1.0)).timeout
		if not Net.is_online() and Time.get_ticks_msec() > 15000:
			get_tree().quit()
			return
