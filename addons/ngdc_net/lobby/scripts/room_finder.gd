class_name RoomFinder
extends Node
## 找房間：主機每秒在「布告欄」（找房間的埠，預設 7778）喊一次「我開了房間」，客戶端聽到就列進清單。
##
## 為什麼要對每張網卡各喊一次：Windows 只對 255.255.255.255 喊的話，通常只從一張網卡送出去，
## 有線的人和 Radmin（Wi-Fi）的人就會有一邊聽不到。所以對每張網卡的網段各喊一次。
## 客戶端用「聽到的聲音是從哪個 IP 來的」去連：有線的人自動連內網 IP，Wi-Fi 的人自動連 Radmin IP。
##
## 同一台電腦多開時，只有第一個遊戲收得到布告欄的埠，後面的會改收下面幾個號碼，主機也會往這幾個號碼喊。

## 房間清單變了
signal rooms_changed()

## 同一台電腦多開時，最多幾個遊戲能同時找房間
const LOCAL_SLOTS: int = 8
## 幾秒沒聽到就當作房間關了
const ROOM_TIMEOUT: float = 3.5

## 房間清單：房間代號 → {"ip", "port", "room", "count", "max", "playing", "time"}
var rooms: Dictionary = {}

var _listener: PacketPeerUDP
var _sender: PacketPeerUDP
var _announce_timer: float = 0.0
var _announcing: bool = false
var _room_id: String = ""
var _clock: float = 0.0


## 開始聽（客戶端在大廳時）。回傳 false＝這台電腦已經有太多遊戲在聽了
func start_listening() -> bool:
	stop_listening()
	var base: int = NetConfig.current().discovery_port
	for slot: int in LOCAL_SLOTS:
		var udp: PacketPeerUDP = PacketPeerUDP.new()
		if udp.bind(base + slot) == OK:
			_listener = udp
			return true
	return false


func stop_listening() -> void:
	if _listener != null:
		_listener.close()
	_listener = null
	rooms.clear()
	rooms_changed.emit()


## 開始喊（主機開房後）
func start_announcing() -> void:
	_sender = PacketPeerUDP.new()
	_sender.set_broadcast_enabled(true)
	_room_id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	_announcing = true
	_announce_timer = 0.0


func stop_announcing() -> void:
	_announcing = false
	if _sender != null:
		_sender.close()
	_sender = null


## 要喊到哪些地址：每張網卡的網段（Radmin 是 26.255.255.255）、全網段、這台電腦自己
static func broadcast_addresses() -> PackedStringArray:
	var result: PackedStringArray = ["255.255.255.255"]
	for info: Dictionary in Net.local_ips():
		var ip: String = info["ip"]
		var parts: PackedStringArray = ip.split(".")
		var address: String = "26.255.255.255" if info["kind"] == "Radmin" else "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
		if not result.has(address):
			result.append(address)
	return result


func _process(delta: float) -> void:
	_clock += delta
	if _announcing:
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = 1.0
			_announce()
	if _listener != null:
		_receive()


func _announce() -> void:
	var net: Net = Net.instance()
	var message: Dictionary = {
		"ngdc": 1,
		"game": GameConfig.current().game_name,
		"id": _room_id,
		"room": net.my_name,
		"port": net.room_port(),
		"count": net.players.size(),
		"max": net.room_max_players(),
		"playing": net.playing,
	}
	var bytes: PackedByteArray = JSON.stringify(message).to_utf8_buffer()
	var base: int = NetConfig.current().discovery_port
	for address: String in broadcast_addresses():
		_sender.set_dest_address(address, base)
		_sender.put_packet(bytes)
	for slot: int in LOCAL_SLOTS:                                 # 同一台電腦多開的遊戲
		_sender.set_dest_address("127.0.0.1", base + slot)
		_sender.put_packet(bytes)


func _receive() -> void:
	var changed: bool = false
	while _listener.get_available_packet_count() > 0:
		var bytes: PackedByteArray = _listener.get_packet()
		var ip: String = _listener.get_packet_ip()
		var data: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if not data is Dictionary or not (data as Dictionary).has("ngdc"):
			continue
		var room: Dictionary = data
		if str(room.get("game", "")) != GameConfig.current().game_name:
			continue                                              # 別款遊戲的房間不列出來
		var id: String = str(room.get("id", ""))
		var old: Dictionary = rooms.get(id, {})
		room["ip"] = ip if old.is_empty() else _better_ip(str(old["ip"]), ip)
		room["time"] = _clock
		room["port"] = int(room.get("port", NetConfig.current().game_port))
		if old.is_empty() or old["count"] != room["count"] or old["playing"] != room["playing"] or old["ip"] != room["ip"]:
			changed = true
		rooms[id] = room
	for id: String in rooms.keys():
		if _clock - float(rooms[id]["time"]) > ROOM_TIMEOUT:
			rooms.erase(id)
			changed = true
	if changed:
		rooms_changed.emit()


## 同一個房間從好幾個 IP 聽到時選哪個：自己這台 > 內網 > Radmin（延遲比較低）
static func _better_ip(a: String, b: String) -> String:
	return a if _ip_rank(a) <= _ip_rank(b) else b


static func _ip_rank(ip: String) -> int:
	if ip.begins_with("127."):
		return 0
	if ip.begins_with("26."):
		return 2
	return 1


func _exit_tree() -> void:
	stop_announcing()
	stop_listening()
