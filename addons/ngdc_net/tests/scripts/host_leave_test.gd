extends Node
## 主機離開測試：這個行程當客戶端，另外開 Godot 行程當主機，玩到一半主機用三種方式離開：
## 按「離開」、正常關掉視窗、當機（被強制結束）。客戶端都要自己回到大廳，名單清空。
##   godot --headless --path . res://addons/ngdc_net/tests/host_leave_test.tscn
## 全部通過 exit code 0。當機要等連線逾時（約 10 秒）才知道。

const LEVEL: String = "res://addons/ngdc_net/tests/net_test_level.tscn"
const PORT: int = 17790
const TIMEOUT: float = 90.0
## 離開方式 → 名字、最多等幾秒回大廳
const MODES: Dictionary[String, Array] = {
	"leave": ["按離開", 8.0],
	"quit": ["關掉視窗", 8.0],
	"crash": ["當機", 25.0],
}

var _fails: PackedStringArray = []
var _passes: int = 0
var _host_pid: int = -1
var _messages: PackedStringArray = []


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--host"):
		_host.call_deferred(args[args.find("--host") + 1], int(args[args.find("--host") + 2]))
	else:
		_client.call_deferred()


func _placeholder() -> void:
	var placeholder: Node = Node.new()                             # 換場景時換掉的是它，測試節點留著
	placeholder.name = "Placeholder"
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder


# ---- 主機（另一個行程）：開房、等客戶端、進關卡、過一下就離開 ----

func _host(mode: String, port: int) -> void:
	_placeholder()
	get_tree().create_timer(TIMEOUT).timeout.connect(get_tree().quit)
	Net.instance().set_my_name("測試主機", false)
	Net.host(port, 4)
	while Net.instance().players.size() < 2:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	Net.start_game(LEVEL)
	await get_tree().create_timer(2.0).timeout
	match mode:
		"leave":
			Net.leave()
			await get_tree().create_timer(3.0).timeout
			get_tree().quit()
		"quit":
			get_tree().quit()
		"crash":
			pass                                                  # 等客戶端把我強制結束


# ---- 客戶端（這個行程） ----

func _client() -> void:
	print("[主機離開測試] 客戶端")
	_placeholder()
	get_tree().create_timer(TIMEOUT).timeout.connect(func() -> void: _finish("超過 %d 秒，測試卡住了" % int(TIMEOUT)))
	Net.instance().set_my_name("測試客戶端", false)
	Net.instance().left.connect(func(message: String) -> void: _messages.append(message))
	var port: int = PORT
	for mode: String in MODES:
		await _round(mode, port)
		port += 1
	_finish()


func _round(mode: String, port: int) -> void:
	var label: String = MODES[mode][0]
	_messages.clear()
	var args: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://addons/ngdc_net/tests/host_leave_test.tscn", "--", "--host", mode, str(port)]
	_host_pid = OS.create_process(OS.get_executable_path(), args)
	await get_tree().create_timer(1.0).timeout
	Net.join("127.0.0.1:%d" % port)
	await _wait(func() -> bool: return _scene_path() == LEVEL, 15.0)
	_check(_scene_path() == LEVEL and Net.is_online(), "%s：客戶端進到關卡" % label)
	if mode == "crash":
		await get_tree().create_timer(2.0).timeout
		OS.kill(_host_pid)
	await _wait(func() -> bool: return _scene_path() == Net.LOBBY_SCENE, MODES[mode][1])
	_check(_scene_path() == Net.LOBBY_SCENE, "%s：客戶端自己回到大廳" % label)
	_check(not Net.is_online() and Net.instance().players.is_empty() and Net.is_host(), "%s：斷線了、名單清空（變回一個人）" % label)
	_check(_messages.has("主機離開了"), "%s：有說「主機離開了」" % label)
	_placeholder()                                                # 下一回合從關卡外開始
	if OS.is_process_running(_host_pid):
		OS.kill(_host_pid)
	await get_tree().create_timer(0.5).timeout


func _scene_path() -> String:
	var scene: Node = get_tree().current_scene
	return scene.scene_file_path if scene != null else ""


func _wait(done: Callable, seconds: float) -> void:
	var start: int = Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - start < seconds * 1000.0:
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
	if _host_pid > 0 and OS.is_process_running(_host_pid):
		OS.kill(_host_pid)
	print("[主機離開測試] %s" % ("全部 PASS（%d 項）" % _passes if _fails.is_empty() else "FAIL：" + "、".join(_fails)))
	Net.leave()
	get_tree().quit(0 if _fails.is_empty() else 1)
