extends Control
## 大廳：輸入名字 → 開房或加入 → 等人 → 主機按「開始」，大家一起進 net_config.tres 的關卡。
##
## 把 lobby.tscn 放進 game_config.tres 的 Levels，標題按「開始遊戲」就會來這裡。
## 找不到房間時可以手動輸入主機的 IP（主機的大廳會顯示自己的 IP）。
##
## 樣子都在 lobby.tscn：打開就能拖位置、改字、改顏色（字型和面板底色在 ui/net_theme.tres）。
## 按鈕顏色：Inspector 的 Theme Type Variation 填 PrimaryButton（綠，往前走：開房、開始）、
## JoinButton（藍，加入）、DangerButton（紅，離開）；空著＝灰。三種顏色在 net_theme.tres 改。
## 名字前面有 % 的節點程式會用到，不要改名字、不要刪；其他的可以隨便改。
## 「一個房間」「一個玩家」是樣本：每找到一間房、每多一個人就複製一份。

const TITLE_SCENE: String = "res://core/screens/title_screen.tscn"

var _finder: RoomFinder
## 選單現在列的地圖（變了才重做，選到一半不會被洗掉）
var _listed_maps: PackedStringArray = []


func _enter_tree() -> void:
	add_to_group("no_pause")


func _ready() -> void:
	_setup_controls()
	_finder = RoomFinder.new()
	add_child(_finder)
	_finder.rooms_changed.connect(_refresh_rooms)
	var net: Net = Net.instance()
	net.players_changed.connect(_refresh)
	net.joined.connect(_refresh)
	net.join_failed.connect(_on_join_failed)
	net.left.connect(func(_message: String) -> void: _refresh())
	_refresh.call_deferred()


func _setup_controls() -> void:
	var config: NetConfig = NetConfig.current()
	%名字.text = Net.instance().my_name
	%名字.text_changed.connect(func(value: String) -> void: Net.instance().set_my_name(value))
	%開房.pressed.connect(_on_host_pressed)
	%進階.toggled.connect(%進階設定.set_visible)
	%最多幾人.min_value = maxi(config.min_players, 1)
	%最多幾人.max_value = config.max_players
	%最多幾人.value = config.max_players
	%埠.value = config.game_port
	%埠說明.text = "（同一台開第二個主機、或 %d 被占走時才改）" % config.game_port
	%IP.text_submitted.connect(func(_text_value: String) -> void: _on_join_pressed(%IP.text))
	%加入.pressed.connect(func() -> void: _on_join_pressed(%IP.text))
	%狀態.text = ""
	%回標題.pressed.connect(func() -> void: SceneManager.change_scene(TITLE_SCENE))
	%一個房間.hide()
	%一個玩家.hide()
	%第二個人.pressed.connect(_on_guest_pressed)
	%選地圖.item_selected.connect(func(index: int) -> void: Net.choose_map(_listed_maps[index]))
	%開始.pressed.connect(func() -> void: Net.start_game())
	%離開房間.pressed.connect(func() -> void: Net.leave())


func _refresh() -> void:
	var online: bool = Net.is_online()
	var connecting: bool = multiplayer.multiplayer_peer is ENetMultiplayerPeer and not online
	%還沒進房間.visible = not online
	%房間裡.visible = online
	if online:
		_finder.stop_listening()
		_refresh_room()
	elif not connecting:
		if not _finder.start_listening():
			%狀態.text = "這台電腦開了太多個遊戲，找不到房間；請手動輸入 IP"
		_refresh_rooms()


# ---------------------------------------------------------
# 還沒進房間：名字、開房、房間清單、手動輸入
# ---------------------------------------------------------

func _refresh_rooms() -> void:
	_clear_copies(%房間清單)
	%找不到.visible = _finder.rooms.is_empty()
	for id: String in _finder.rooms:
		var room: Dictionary = _finder.rooms[id]
		var full: bool = int(room["count"]) >= int(room["max"])
		var label: String = "%s 的房間　%d/%d 人　%s:%d" % [room["room"], room["count"], room["max"], room["ip"], room["port"]]
		if room["playing"]:
			label += "　遊戲中，下一局加入"
		if full:
			label += "　滿了"
		var address: String = "%s:%d" % [room["ip"], room["port"]]
		var button: Button = _copy(%一個房間) as Button
		button.text = label
		button.disabled = full
		button.pressed.connect(func() -> void: _on_join_pressed(address))


func _on_host_pressed() -> void:
	var err: Error = Net.host(int(%埠.value), int(%最多幾人.value))
	if err != OK:
		%狀態.text = "開不了房：埠 %d 可能被別的程式占走了，打開「進階」換一個號碼試試" % int(%埠.value)
		return
	%狀態.text = ""
	_refresh()


func _on_join_pressed(address: String) -> void:
	if address.strip_edges() == "":
		%狀態.text = "請輸入主機的 IP"
		return
	var err: Error = Net.join(address)
	%狀態.text = "連線中……" if err == OK else "IP 的格式不對"


func _on_guest_pressed() -> void:
	if Net.has_guest():
		Net.remove_guest()
	else:
		Net.add_guest()


func _on_join_failed(message: String) -> void:
	%狀態.text = message
	_refresh()


# ---------------------------------------------------------
# 進房間之後：玩家名單、IP、開始
# ---------------------------------------------------------

func _refresh_room() -> void:
	var net: Net = Net.instance()
	var host_name: String = Net.player_name(1)
	%房間名.text = "%s 的房間（%d/%d 人）" % [host_name, net.players.size(), net.room_max_players() if Net.is_host() else net.players.size()]
	if Net.is_host():
		var lines: PackedStringArray = []
		for info: Dictionary in Net.local_ips():
			lines.append("%s（%s）" % [info["ip"], info["kind"]])
		var port_note: String = "" if net.room_port() == NetConfig.current().game_port else "　埠 %d（加入時打 IP:%d）" % [net.room_port(), net.room_port()]
		%IP說明.text = "找不到房間的人可以手動輸入：" + "　".join(lines) + port_note
	else:
		%IP說明.text = ""
	%IP說明.visible = %IP說明.text != ""
	_clear_copies(%玩家清單)
	for id: int in Net.sort_ids(net.players.keys()):
		var label: Label = _copy(%一個玩家) as Label
		label.text = "■ " + Net.player_name(id) + ("（主機）" if id == 1 else "") + ("（你）" if Net.is_local(id) else "")
		label.add_theme_color_override("font_color", Net.player_color(id))
	%第二個人.text = "移除 2P" if Net.has_guest() else "＋同一台電腦第二個人（2P 用方向鍵、Enter、右 Ctrl）"
	_refresh_maps()
	var min_players: int = NetConfig.current().min_players
	%開始.visible = Net.is_host()
	%開始.disabled = net.players.size() < min_players or net.next_map == ""
	if net.next_map == "":
		%等待.text = "net_config.tres 還沒設定「地圖」"
	elif not Net.is_host():
		%等待.text = "等主機按開始"
	elif net.players.size() < min_players:
		%等待.text = "還差 %d 人才能開始" % (min_players - net.players.size())
	else:
		%等待.text = ""


## 地圖：主機用選單選（只有一張就不用選），其他人看主機選了哪一張
func _refresh_maps() -> void:
	var next_map: String = Net.instance().next_map
	var list: PackedStringArray = Net.maps() if Net.is_host() else PackedStringArray()
	%選地圖.visible = list.size() > 1
	%地圖名.visible = not %選地圖.visible
	%地圖名.text = Net.map_name(next_map) if next_map != "" else "（還沒設定）"
	if list != _listed_maps:
		_listed_maps = list
		%選地圖.clear()
		for path: String in list:
			%選地圖.add_item(Net.map_name(path))
	%選地圖.select(_listed_maps.find(next_map))


# ---------------------------------------------------------
# 小工具：複製樣本（「一個房間」「一個玩家」）
# ---------------------------------------------------------

func _copy(sample: Control) -> Control:
	var copy: Control = sample.duplicate() as Control
	copy.unique_name_in_owner = false
	copy.set_meta(&"lobby_copy", true)
	copy.show()
	sample.get_parent().add_child(copy)
	return copy


func _clear_copies(list: Node) -> void:
	for child: Node in list.get_children():
		if child.has_meta(&"lobby_copy"):
			list.remove_child(child)
			child.queue_free()
