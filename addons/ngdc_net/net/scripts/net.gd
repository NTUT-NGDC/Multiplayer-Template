class_name Net
extends Node
## 連線：開房、加入、玩家名單、事件、大家一起換關卡。不用放進場景，第一次用到時自動建立。
##
## 常用的：
##   Net.is_host()            我是不是主機（沒連線、一個人玩的時候也是 true）
##   Net.my_id()              我的玩家編號（主機是 1）
##   Net.is_local(id)         這個玩家是不是在這台電腦上玩（我自己，或同一台的 2P）
##   Net.add_guest()          同一台電腦加第二個人（2P 用方向鍵）
##   Net.send("撿到金幣", {"who": 2})   發事件，每台都會收到 Net.instance().event
##   Net.player_name(id)、Net.player_color(id)
##
## 原則：規則和結果在主機算，手感和特效在每台自己播。
## 積木（NetSync、Stat、Interactable、Zone、NetRound……）已經照這個原則做好，大部分時候不用自己碰 Net。

## 玩家名單變了（有人加入、離開、改名）
signal players_changed()
## 有人加入房間
signal player_joined(id: int)
## 有人離開房間
signal player_left(id: int)
## 我成功加入房間（客戶端）
signal joined()
## 加入失敗（連不上、房間滿了）
signal join_failed(message: String)
## 我離開房間了（自己離開、主機關掉、斷線）
signal left(message: String)
## 收到事件（每台都會收到，包含發的人自己）
signal event(name: String, data: Dictionary, from_id: int)
## 大家都載完關卡、開始了（每台都會收到）
signal game_started(scene_path: String)
## 哪些人看得到同步的東西變了（積木內部用）
signal visibility_changed()

const LOBBY_SCENE: String = "res://addons/ngdc_net/lobby/lobby.tscn"
## 跳一行字、「離開房間？」、F9 連線資訊的畫面（打開就能改樣子）
const OVERLAY_SCENE: String = "res://addons/ngdc_net/net/net_overlay.tscn"
const SETTINGS_FILE: String = "user://net.cfg"
## 單機測試假人的編號從這裡開始（只有沒連線時才有假人，不會跟真的玩家撞號）
const DUMMY_ID: int = 1000
## 玩家顏色，照加入順序分配
const COLORS: Array[Color] = [
	Color("#e6564e"), Color("#4e8fe6"), Color("#5cc46a"), Color("#f2c14e"),
	Color("#b46ee6"), Color("#4ed6d6"), Color("#f28c3c"), Color("#e66eb4"),
	Color("#9ad14e"), Color("#6e7be6"), Color("#d6a46e"), Color("#4ee69a"),
	Color("#e6e64e"), Color("#a0a0a0"), Color("#8c4e2e"), Color("#ffffff"),
]

static var _instance: Net

## 玩家名單：編號 → {"name": 名字, "color": 顏色, "in_game": 這一局有沒有參加}
var players: Dictionary = {}
## 房間正在玩（不是在大廳等）
var playing: bool = false
## 這一局的關卡
var scene_path: String = ""
## 主機在大廳選的地圖：按「開始」進這一關（主機改，每台同步）
var next_map: String = ""
## 我的名字（存在 user://，下次開遊戲還記得）
var my_name: String = ""
## 這台電腦要不要第二個人（2P）。離開房間也記得，下次開房、加入會自動帶著
var local_guest: bool = false

var _max_players: int = 16
var _port: int = 7777
## 主機：這一局哪些人已經載完關卡
var _loaded: Dictionary = {}
## 主機：已經通知「開始」的關卡（避免重複通知）
var _started_path: String = ""
var _ui: NetOverlay
var _finder: RoomFinder


# =========================================================
# 給大家用的（static，直接 Net.xxx() 呼叫）
# =========================================================

## 全場共用的那一個（第一次用到時自動建立）
static func instance() -> Net:
	if _instance == null or not is_instance_valid(_instance):
		_instance = Net.new()
		_instance.name = "Net"
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		tree.root.add_child.call_deferred(_instance)
	return _instance


## 我是不是主機。沒連線（一個人玩、F6 測試）也算主機
static func is_host() -> bool:
	return _mp().is_server()


## 我的玩家編號：主機是 1，客戶端是一串數字
static func my_id() -> int:
	return _mp().get_unique_id()


## 有沒有連線中（開房或加入了）
static func is_online() -> bool:
	var peer: MultiplayerPeer = _mp().multiplayer_peer
	return peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## 開房（我當主機）。port、max_players 給 0 就用 net_config.tres 的
static func host(port: int = 0, max_players: int = 0) -> Error:
	return instance()._host(port, max_players)


## 加入房間。address 可以是「IP」或「IP:埠」（像 Minecraft），沒寫埠就用預設的
static func join(address: String) -> Error:
	return instance()._join(address)


## 離開房間（主機離開的話，大家都會被送回大廳）
static func leave(message: String = "") -> void:
	instance()._leave(message)


## 發事件：每台都會收到 Net.instance().event(name, data, 誰發的)，包含自己
static func send(event_name: String, data: Dictionary = {}) -> void:
	instance()._send(event_name, data)


## 叫每台的「同一個節點」都發出這個 signal（積木內部用，主機判定之後通知大家）。
## 客戶端呼叫的話（例如自己的角色踩到彈跳墊）會先送到主機，再由主機通知大家
static func emit_everywhere(node: Node, signal_name: StringName, args: Array = []) -> void:
	instance()._emit_everywhere(node, signal_name, args)


## 主機用：大家一起進關卡（大廳的「開始」、結算的「再玩一次」）
static func start_game(path: String = "") -> void:
	instance()._start_game(path)


## Ping：客戶端到主機來回幾毫秒（主機、沒連線＝-1）
static func ping() -> int:
	var peer: ENetMultiplayerPeer = _mp().multiplayer_peer as ENetMultiplayerPeer
	if peer == null or _mp().is_server() or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return -1
	var host_peer: ENetPacketPeer = peer.get_peer(1)
	return int(host_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if host_peer != null else -1


## 大廳可以選的地圖：net_config.tres 的「地圖」＋「地圖資料夾」裡的關卡（檔名 _ 開頭的不算）；第一張是預設的
static func maps() -> PackedStringArray:
	return NetConfig.current().map_paths()


## 地圖顯示的名字（檔名）
static func map_name(path: String) -> String:
	return path.get_file().get_basename()


## 主機用：大廳選地圖，按「開始」就進這一關（每台的大廳都會顯示）
static func choose_map(path: String) -> void:
	var net: Net = instance()
	if not net.multiplayer.is_server() or net.next_map == path:
		return
	net.next_map = path
	if is_online():
		net._sync_room.rpc(net.players, net.playing, path)
	net.players_changed.emit()


## 主機用：大家一起回大廳
static func back_to_lobby() -> void:
	instance()._back_to_lobby()


## 這一局有參加的玩家編號（沒連線時只有自己 1，有 2P 再加 -1）
static func game_player_ids() -> Array[int]:
	var ids: Array[int] = []
	if not is_online():
		ids.append(1)
		if instance().local_guest:
			ids.append(-1)
		return ids
	for id: int in instance().players:
		if instance().players[id]["in_game"]:
			ids.append(id)
	return sort_ids(ids)


## 照加入的順序排：主機、主機的 2P、其他人、他的 2P……
static func sort_ids(ids: Array) -> Array[int]:
	var sorted: Array[int] = []
	sorted.assign(ids)
	sorted.sort_custom(func(a: int, b: int) -> bool: return absi(a) < absi(b) or (absi(a) == absi(b) and a > b))
	return sorted


## 這個玩家是不是在這台電腦上玩（我自己，或同一台電腦的 2P）。
## 找「我的角色」用這個（或 NetPlayer.is_me()），不要用 id == Net.my_id()，不然 2P 會被當成別人
static func is_local(id: int) -> bool:
	return absi(id) == my_id()


## 同一台電腦的第二個人（2P）的編號＝負的自己的編號
static func guest_id() -> int:
	return -my_id()


## 同一台電腦加第二個人（2P 用方向鍵、Enter、右 Ctrl）。連線中要主機同意（人滿了會被拒絕）
static func add_guest() -> void:
	instance()._add_local_guest()


## 拿掉同一台電腦的第二個人
static func remove_guest() -> void:
	instance()._remove_local_guest()


## 這台電腦現在有沒有 2P
static func has_guest() -> bool:
	if not is_online():
		return instance().local_guest
	return instance().players.has(guest_id())


## 是不是單機測試的假人（PlayerSpawner 的「單機測試假人」生的，編號從 DUMMY_ID 開始）
static func is_dummy(id: int) -> bool:
	return not is_online() and id >= DUMMY_ID


## 玩家的名字
static func player_name(id: int) -> String:
	var info: Dictionary = instance().players.get(id, {})
	if info.is_empty():
		if id == my_id():
			return instance().my_name
		if is_dummy(id):
			return "假人 %d" % (id - DUMMY_ID + 1)
		return instance().my_name + " 2P" if id == guest_id() else "玩家 %d" % id
	return info["name"]


## 玩家的顏色
static func player_color(id: int) -> Color:
	var info: Dictionary = instance().players.get(id, {})
	if info.is_empty():
		if is_dummy(id):
			return COLORS[(id - DUMMY_ID + 2) % COLORS.size()]
		return COLORS[1] if id < 0 else COLORS[0]
	return info["color"]


## 畫面中間跳一行字，幾秒後消失
static func toast(message: String) -> void:
	instance()._overlay().toast(message)


## 這台電腦的 IP（不含 127.0.0.1）：[{"ip": "192.168.0.18", "kind": "內網"}, {"ip": "26.x.x.x", "kind": "Radmin"}]
static func local_ips() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for itf: Dictionary in IP.get_local_interfaces():
		for address: String in itf["addresses"]:
			if address.contains(":") or address.begins_with("127.") or address.begins_with("169.254."):
				continue                                          # 跳過 IPv6、自己、沒拿到 IP 的網卡
			result.append({"ip": address, "kind": "Radmin" if address.begins_with("26.") else "內網", "name": itf["friendly"]})
	return result


## 這個玩家現在看得到關卡裡同步的東西嗎（載完這一局的關卡才看得到；主機會把名單傳給大家）
static func can_see(peer_id: int) -> bool:
	return instance()._loaded.has(peer_id)


static func _mp() -> MultiplayerAPI:
	return (Engine.get_main_loop() as SceneTree).get_multiplayer()


# =========================================================
# 內部
# =========================================================

func _init() -> void:
	_load_name()
	PlayerInput.setup_keys()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	get_tree().scene_changed.connect(_on_scene_changed)
	_overlay()
	_check_game_config()


## game_config.tres 的 Levels 放了大廳以外的關卡：起手包會當成單機闖關（關卡選擇、下一關），不會進大廳
func _check_game_config() -> void:
	var levels: PackedStringArray = GameConfig.current().level_paths()
	if levels.has(LOBBY_SCENE) and levels.size() > 1:
		push_warning("game_config.tres 的 Levels 除了大廳還有別的關卡：連線遊戲的關卡要放 net_config.tres 的「地圖」，Levels 只放 lobby.tscn（不然開始遊戲會先到關卡選擇、跳過大廳）")


func _overlay() -> NetOverlay:
	if _ui == null:
		_ui = (load(OVERLAY_SCENE) as PackedScene).instantiate() as NetOverlay
		add_child(_ui)
	return _ui


func _load_name() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_FILE) == OK:
		my_name = cfg.get_value("player", "name", "")
	if my_name == "":
		my_name = "玩家%d" % (randi() % 900 + 100)


## 改我的名字（大廳用）。save＝存起來，下次開遊戲還記得
func set_my_name(value: String, save: bool = true) -> void:
	my_name = value.strip_edges().left(12)
	if not save:
		return
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("player", "name", my_name)
	cfg.save(SETTINGS_FILE)


func _host(port: int, max_players: int) -> Error:
	_close()
	var config: NetConfig = NetConfig.current()
	_port = port if port > 0 else config.game_port
	_max_players = max_players if max_players > 0 else config.max_players
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(_port, maxi(_max_players - 1, 1))
	if err != OK:
		return err
	_mp().multiplayer_peer = peer
	players = {1: {"name": my_name, "color": COLORS[0], "in_game": false}}
	if local_guest:
		players[-1] = {"name": my_name + " 2P", "color": COLORS[1], "in_game": false}
	playing = false
	if next_map == "" or not maps().has(next_map):
		next_map = config.first_map()
	players_changed.emit()
	_announcer().start_announcing()                               # 遊戲中也繼續喊，在大廳的人看得到「遊戲中，下一局加入」
	return OK


func _announcer() -> RoomFinder:
	if _finder == null:
		_finder = RoomFinder.new()
		_finder.name = "Announcer"
		add_child(_finder)
	return _finder


## 主機的埠和人數上限（大廳顯示用）
func room_port() -> int:
	return _port


func room_max_players() -> int:
	return _max_players


func _join(address: String) -> Error:
	_close()
	var ip: String = address.strip_edges()
	var port: int = NetConfig.current().game_port
	var colon: int = ip.rfind(":")
	if colon > 0 and not ip.contains("::"):
		port = ip.substr(colon + 1).to_int()
		ip = ip.substr(0, colon)
	if ip == "":
		return ERR_INVALID_PARAMETER
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(ip, port)
	if err != OK:
		return err
	_mp().multiplayer_peer = peer
	_port = port
	return OK


func _leave(message: String) -> void:
	var was_online: bool = _mp().multiplayer_peer is ENetMultiplayerPeer   # 主機斷線時連線已經斷了，is_online() 會是 false：看有沒有開房／加入過
	_close()
	left.emit(message)
	if message != "":
		toast(message)
	var scene: Node = get_tree().current_scene
	if was_online and scene != null and scene.scene_file_path != LOBBY_SCENE and not scene.is_in_group("no_pause"):
		SceneManager.change_scene(LOBBY_SCENE)


func _close() -> void:
	if _finder != null:
		_finder.stop_announcing()
	if _mp().multiplayer_peer is ENetMultiplayerPeer:
		_mp().multiplayer_peer.close()
	_mp().multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	_loaded.clear()
	playing = false
	players_changed.emit()


func _on_peer_connected(_id: int) -> void:
	pass                                                          # 等對方報名字（_register）才算加入


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server() or not players.has(id):
		return
	players.erase(id)
	var had_guest: bool = players.erase(-id)                      # 他的 2P 一起走
	_loaded.erase(id)
	_share_loaded()
	_sync_room.rpc(players, playing, next_map)
	player_left.emit(id)
	if had_guest:
		player_left.emit(-id)
	players_changed.emit()
	_check_all_loaded()


func _on_connected_to_server() -> void:
	_register.rpc_id(1, my_name)


func _on_connection_failed() -> void:
	_close()
	join_failed.emit("連不上主機：檢查 IP、主機有沒有開房、防火牆有沒有允許")


func _on_server_disconnected() -> void:
	_leave("主機離開了")


## 客戶端 → 主機：我來了，我叫什麼名字
@rpc("any_peer", "reliable")
func _register(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id: int = multiplayer.get_remote_sender_id()
	if players.size() >= _max_players:
		_rejected.rpc_id(id, "房間滿了（最多 %d 人）" % _max_players)
		return
	players[id] = {"name": player_name, "color": _free_color(), "in_game": false}
	_sync_room.rpc(players, playing, next_map)
	_welcome.rpc_id(id)
	player_joined.emit(id)
	players_changed.emit()


@rpc("authority", "reliable")
func _welcome() -> void:
	joined.emit()
	if playing:
		toast("遊戲進行中，下一局開始時會一起進去")
	if local_guest:
		_request_guest.rpc_id(1)                                  # 開房前就說要 2P：加入後順便報名


# ---- 同一台電腦的第二個人（2P）----

func _add_local_guest() -> void:
	local_guest = true
	if not is_online():
		player_joined.emit(-1)                                    # 單機：關卡裡的 PlayerSpawner 會把 2P 生出來
		players_changed.emit()
	elif multiplayer.is_server():
		_add_guest_for(1)
	else:
		_request_guest.rpc_id(1)


func _remove_local_guest() -> void:
	local_guest = false
	if not is_online():
		player_left.emit(-1)
		players_changed.emit()
	elif multiplayer.is_server():
		_remove_guest_for(1)
	else:
		_drop_guest.rpc_id(1)


## 客戶端 → 主機：我這台要加 2P
@rpc("any_peer", "reliable")
func _request_guest() -> void:
	if multiplayer.is_server():
		_add_guest_for(multiplayer.get_remote_sender_id())


## 客戶端 → 主機：我這台的 2P 不玩了
@rpc("any_peer", "reliable")
func _drop_guest() -> void:
	if multiplayer.is_server():
		_remove_guest_for(multiplayer.get_remote_sender_id())


func _add_guest_for(owner_id: int) -> void:
	if not players.has(owner_id) or players.has(-owner_id):
		return
	if players.size() >= _max_players:
		_guest_rejected(owner_id, "房間滿了（最多 %d 人），不能加 2P" % _max_players)
		return
	players[-owner_id] = {"name": str(players[owner_id]["name"]) + " 2P", "color": _free_color(), "in_game": false}
	_sync_room.rpc(players, playing, next_map)
	player_joined.emit(-owner_id)
	players_changed.emit()
	if playing:
		_tell(owner_id, "2P 下一局開始時一起進去")


func _remove_guest_for(owner_id: int) -> void:
	if not players.erase(-owner_id):
		return
	_sync_room.rpc(players, playing, next_map)
	player_left.emit(-owner_id)
	players_changed.emit()
	_check_all_loaded()


func _guest_rejected(owner_id: int, message: String) -> void:
	if owner_id == 1:
		local_guest = false
		toast(message)
	else:
		_guest_refused.rpc_id(owner_id, message)


@rpc("authority", "reliable")
func _guest_refused(message: String) -> void:
	local_guest = false
	toast(message)
	players_changed.emit()


## 主機：在某一台的畫面上跳字
func _tell(id: int, message: String) -> void:
	if id == 1:
		toast(message)
	else:
		_toast.rpc_id(id, message)


@rpc("authority", "reliable")
func _toast(message: String) -> void:
	toast(message)


@rpc("authority", "reliable")
func _rejected(message: String) -> void:
	_close()
	join_failed.emit(message)


## 主機 → 大家：最新的玩家名單
@rpc("authority", "reliable")
func _sync_room(new_players: Dictionary, is_playing: bool, map: String) -> void:
	var old: Dictionary = players
	players = new_players
	playing = is_playing
	next_map = map
	for id: int in players:
		if not old.has(id) and not is_local(id):
			player_joined.emit(id)
	for id: int in old:
		if not players.has(id):
			player_left.emit(id)
	players_changed.emit()


func _free_color() -> Color:
	var used: Array[Color] = []
	for id: int in players:
		used.append(players[id]["color"])
	for color: Color in COLORS:
		if not used.has(color):
			return color
	return Color.from_hsv(randf(), 0.6, 0.9)


func _send(event_name: String, data: Dictionary) -> void:
	if not is_online():
		event.emit(event_name, data, my_id())
	elif multiplayer.is_server():
		_event.rpc(event_name, data, 1)
		event.emit(event_name, data, 1)
	else:
		_relay_event.rpc_id(1, event_name, data)


## 客戶端 → 主機：幫我轉給大家（大家收到的順序就會一樣）
@rpc("any_peer", "reliable")
func _relay_event(event_name: String, data: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var from_id: int = multiplayer.get_remote_sender_id()
	_event.rpc(event_name, data, from_id)
	event.emit(event_name, data, from_id)


@rpc("authority", "reliable")
func _event(event_name: String, data: Dictionary, from_id: int) -> void:
	event.emit(event_name, data, from_id)


func _emit_everywhere(node: Node, signal_name: StringName, args: Array) -> void:
	var encoded: Array = []
	for arg: Variant in args:
		encoded.append({"__node": str(arg.get_path())} if arg is Node else arg)
	if is_online() and not multiplayer.is_server():
		_relay_emit.rpc_id(1, str(node.get_path()), signal_name, encoded)   # 客戶端：交給主機通知大家（自己也會收到）
		return
	node.emit_signal.callv([signal_name] + args)
	if not is_online():
		return
	for id: int in _loaded:
		if id != 1:
			_remote_emit.rpc_id(id, str(node.get_path()), signal_name, encoded)


## 客戶端 → 主機：幫我通知大家（自己的角色在客戶端算，踩到彈跳墊、進傳送門是客戶端先知道）
@rpc("any_peer", "reliable")
func _relay_emit(path: String, signal_name: StringName, encoded: Array) -> void:
	var node: Node = get_node_or_null(path) if multiplayer.is_server() else null
	if node != null:
		_emit_everywhere(node, signal_name, _decode(encoded))


@rpc("authority", "reliable")
func _remote_emit(path: String, signal_name: StringName, encoded: Array) -> void:
	var node: Node = get_node_or_null(path)
	if node != null:
		node.emit_signal.callv([signal_name] + _decode(encoded))


func _decode(encoded: Array) -> Array:
	var args: Array = []
	for arg: Variant in encoded:
		if arg is Dictionary and (arg as Dictionary).has("__node"):
			args.append(get_node_or_null(str(arg["__node"])))
		else:
			args.append(arg)
	return args


func _start_game(path: String) -> void:
	if not multiplayer.is_server():
		return
	if path == "":
		path = next_map if next_map != "" else NetConfig.current().first_map()   # 大廳選的地圖
	if not is_online():
		SceneManager.change_scene(path)
		return
	scene_path = path
	playing = true
	_loaded.clear()
	_started_path = ""
	_share_loaded()
	for id: int in players:
		players[id]["in_game"] = true                             # 在大廳等的人這一局也一起進去
	_sync_room.rpc(players, playing, next_map)
	_load_scene.rpc(path)
	_load_scene(path)


func _back_to_lobby() -> void:
	if not multiplayer.is_server():
		return
	if not is_online():
		SceneManager.change_scene(LOBBY_SCENE)
		return
	playing = false
	_loaded.clear()
	_share_loaded()
	for id: int in players:
		players[id]["in_game"] = false
	_sync_room.rpc(players, playing, next_map)
	_load_scene.rpc(LOBBY_SCENE)
	_load_scene(LOBBY_SCENE)


## 主機 → 大家：換到這個場景，載完跟我說
@rpc("authority", "reliable")
func _load_scene(path: String) -> void:
	scene_path = path
	SceneManager.change_scene(path, -1.0, false, SceneManager.TransitionType.FADE)
	await get_tree().scene_changed
	if path == LOBBY_SCENE:
		return
	if multiplayer.is_server():
		_mark_loaded(1)
	else:
		_report_loaded.rpc_id(1, path)


@rpc("any_peer", "reliable")
func _report_loaded(path: String) -> void:
	if multiplayer.is_server() and path == scene_path:
		_mark_loaded(multiplayer.get_remote_sender_id())


func _mark_loaded(id: int) -> void:
	_loaded[id] = true
	_share_loaded()
	_check_all_loaded()


## 主機：誰載完關卡了，告訴大家（客戶端傳自己角色的位置時，也只傳給載完的人）
func _share_loaded() -> void:
	visibility_changed.emit()
	if is_online() and multiplayer.is_server():
		_sync_loaded.rpc(_loaded.keys())


@rpc("authority", "reliable")
func _sync_loaded(ids: Array) -> void:
	_loaded.clear()
	for id: int in ids:
		_loaded[id] = true
	visibility_changed.emit()


## 這一局的人都載完了：通知大家開始（玩家角色這時才生出來）
func _check_all_loaded() -> void:
	if not multiplayer.is_server() or not playing or _loaded.is_empty():
		return
	for id: int in game_player_ids():
		if not _loaded.has(absi(id)):                             # 2P 跟著同一台電腦一起載
			return
	if _started_path == scene_path:
		return
	_started_path = scene_path
	_game_started.rpc(scene_path)
	game_started.emit(scene_path)


@rpc("authority", "reliable")
func _game_started(path: String) -> void:
	game_started.emit(path)


## 換場景時：連線中的關卡關掉暫停選單（暫停會停掉主機的物理），Esc 改成「離開房間」
func _on_scene_changed() -> void:
	_apply_pause_rule.call_deferred()


func _apply_pause_rule() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null or scene.is_in_group("no_pause"):
		return
	if is_online():
		GameFlow.set_pause_enabled(false)


func _unhandled_input(input_event: InputEvent) -> void:
	if input_event is InputEventKey and (input_event as InputEventKey).pressed and not (input_event as InputEventKey).echo:
		if (input_event as InputEventKey).keycode == KEY_F9:
			_overlay().toggle_debug()
			get_viewport().set_input_as_handled()
			return
		if (input_event as InputEventKey).keycode == KEY_F3:
			_overlay().toggle_stats()
			get_viewport().set_input_as_handled()
			return
	if not is_online() or not input_event.is_action_pressed("pause"):
		return
	var scene: Node = get_tree().current_scene
	if scene == null or scene.is_in_group("no_pause"):
		return
	_overlay().ask_leave()
	get_viewport().set_input_as_handled()
