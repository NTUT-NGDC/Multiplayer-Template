extends Control
## 大廳：輸入名字 → 開房或加入 → 等人 → 主機按「開始」，大家一起進 net_config.tres 的關卡。
##
## 把 lobby.tscn 放進 game_config.tres 的 Levels，標題按「開始遊戲」就會來這裡。
## 找不到房間時可以手動輸入主機的 IP（主機的大廳會顯示自己的 IP）。

const TITLE_SCENE: String = "res://core/screens/title_screen.tscn"

var _finder: RoomFinder
var _name_edit: LineEdit
var _setup: VBoxContainer
var _room: VBoxContainer
var _room_list: VBoxContainer
var _empty_hint: Label
var _address_edit: LineEdit
var _status: Label
var _advanced: VBoxContainer
var _port_spin: SpinBox
var _max_spin: SpinBox
var _room_title: Label
var _ip_label: Label
var _player_list: VBoxContainer
var _start_button: Button
var _wait_label: Label
var _guest_button: Button
var _map_pick: OptionButton
var _map_label: Label
## 選單現在列的地圖（變了才重做，選到一半不會被洗掉）
var _listed_maps: PackedStringArray = []


func _enter_tree() -> void:
	add_to_group("no_pause")


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background: ColorRect = ColorRect.new()
	background.color = Color(0.13, 0.14, 0.17)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	_build_setup()
	_build_room()
	_finder = RoomFinder.new()
	add_child(_finder)
	_finder.rooms_changed.connect(_refresh_rooms)
	var net: Net = Net.instance()
	net.players_changed.connect(_refresh)
	net.joined.connect(_refresh)
	net.join_failed.connect(_on_join_failed)
	net.left.connect(func(_message: String) -> void: _refresh())
	_refresh.call_deferred()


func _refresh() -> void:
	var online: bool = Net.is_online()
	var connecting: bool = multiplayer.multiplayer_peer is ENetMultiplayerPeer and not online
	_setup.visible = not online
	_room.visible = online
	if online:
		_finder.stop_listening()
		_refresh_room()
	elif not connecting:
		if not _finder.start_listening():
			_status.text = "這台電腦開了太多個遊戲，找不到房間；請手動輸入 IP"
		_refresh_rooms()


# ---------------------------------------------------------
# 還沒進房間：名字、開房、房間清單、手動輸入
# ---------------------------------------------------------

func _build_setup() -> void:
	_setup = _column(Vector2(140, 56), 1000)
	_setup.add_child(_title("連線大廳"))

	var name_row: HBoxContainer = _row(_setup)
	name_row.add_child(_text("你的名字"))
	_name_edit = LineEdit.new()
	_name_edit.text = Net.instance().my_name
	_name_edit.max_length = 12
	_name_edit.custom_minimum_size.x = 240
	_name_edit.text_changed.connect(func(value: String) -> void: Net.instance().set_my_name(value))
	name_row.add_child(_name_edit)

	var host_row: HBoxContainer = _row(_setup)
	var host_button: Button = _button("開房（我當主機）", _on_host_pressed)
	host_row.add_child(host_button)
	var advanced_toggle: CheckButton = CheckButton.new()
	advanced_toggle.text = "進階"
	host_row.add_child(advanced_toggle)
	_advanced = VBoxContainer.new()
	_advanced.hide()
	advanced_toggle.toggled.connect(_advanced.set_visible)
	_setup.add_child(_advanced)
	var config: NetConfig = NetConfig.current()
	var advanced_row: HBoxContainer = _row(_advanced)
	advanced_row.add_child(_text("最多幾人"))
	_max_spin = SpinBox.new()
	_max_spin.min_value = maxi(config.min_players, 1)
	_max_spin.max_value = config.max_players
	_max_spin.value = config.max_players
	advanced_row.add_child(_max_spin)
	advanced_row.add_child(_text("　埠"))
	_port_spin = SpinBox.new()
	_port_spin.min_value = 1024
	_port_spin.max_value = 65535
	_port_spin.value = config.game_port
	advanced_row.add_child(_port_spin)
	advanced_row.add_child(_text("（同一台開第二個主機、或 %d 被占走時才改）" % config.game_port, 11))

	_setup.add_child(_text("找到的房間（同一個網路裡、同一款遊戲）"))
	_room_list = VBoxContainer.new()
	_room_list.add_theme_constant_override("separation", 6)
	_setup.add_child(_room_list)
	_empty_hint = _text("還沒找到房間……主機要先按「開房」；一直找不到就用下面手動輸入", 11)
	_setup.add_child(_empty_hint)

	var join_row: HBoxContainer = _row(_setup)
	join_row.add_child(_text("手動加入"))
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "主機的 IP，例如 192.168.0.18 或 26.63.1.124:7777"
	_address_edit.custom_minimum_size.x = 440
	_address_edit.text_submitted.connect(func(_text_value: String) -> void: _on_join_pressed(_address_edit.text))
	join_row.add_child(_address_edit)
	join_row.add_child(_button("加入", func() -> void: _on_join_pressed(_address_edit.text)))

	_status = _text("", 22)
	_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
	_setup.add_child(_status)
	_setup.add_child(_button("回標題", func() -> void: SceneManager.change_scene(TITLE_SCENE)))


func _refresh_rooms() -> void:
	for child: Node in _room_list.get_children():
		child.queue_free()
	_empty_hint.visible = _finder.rooms.is_empty()
	for id: String in _finder.rooms:
		var room: Dictionary = _finder.rooms[id]
		var full: bool = int(room["count"]) >= int(room["max"])
		var label: String = "%s 的房間　%d/%d 人　%s:%d" % [room["room"], room["count"], room["max"], room["ip"], room["port"]]
		if room["playing"]:
			label += "　遊戲中，下一局加入"
		if full:
			label += "　滿了"
		var address: String = "%s:%d" % [room["ip"], room["port"]]
		var button: Button = _button(label, func() -> void: _on_join_pressed(address))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = full
		_room_list.add_child(button)


func _on_host_pressed() -> void:
	var err: Error = Net.host(int(_port_spin.value), int(_max_spin.value))
	if err != OK:
		_status.text = "開不了房：埠 %d 可能被別的程式占走了，打開「進階」換一個號碼試試" % int(_port_spin.value)
		return
	_status.text = ""
	_refresh()


func _on_join_pressed(address: String) -> void:
	if address.strip_edges() == "":
		_status.text = "請輸入主機的 IP"
		return
	var err: Error = Net.join(address)
	_status.text = "連線中……" if err == OK else "IP 的格式不對"


func _on_guest_pressed() -> void:
	if Net.has_guest():
		Net.remove_guest()
	else:
		Net.add_guest()


func _on_join_failed(message: String) -> void:
	_status.text = message
	_refresh()


# ---------------------------------------------------------
# 進房間之後：玩家名單、IP、開始
# ---------------------------------------------------------

func _build_room() -> void:
	_room = _column(Vector2(140, 56), 1000)
	_room_title = _title("")
	_room.add_child(_room_title)
	_ip_label = _text("", 22)
	_ip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room.add_child(_ip_label)
	_player_list = VBoxContainer.new()
	_player_list.add_theme_constant_override("separation", 4)
	_room.add_child(_player_list)
	_guest_button = _button("", _on_guest_pressed)
	_room.add_child(_guest_button)
	var map_row: HBoxContainer = _row(_room)
	map_row.add_child(_text("地圖"))
	_map_pick = OptionButton.new()
	_map_pick.add_theme_font_size_override("font_size", 22)
	_map_pick.custom_minimum_size.x = 260
	_map_pick.item_selected.connect(func(index: int) -> void: Net.choose_map(_listed_maps[index]))
	map_row.add_child(_map_pick)
	_map_label = _text("", 22)
	map_row.add_child(_map_label)
	var row: HBoxContainer = _row(_room)
	_start_button = _button("開始", func() -> void: Net.start_game())
	row.add_child(_start_button)
	_wait_label = _text("")
	row.add_child(_wait_label)
	_room.add_child(_button("離開房間", func() -> void: Net.leave()))


func _refresh_room() -> void:
	var net: Net = Net.instance()
	var host_name: String = Net.player_name(1)
	_room_title.text = "%s 的房間（%d/%d 人）" % [host_name, net.players.size(), net.room_max_players() if Net.is_host() else net.players.size()]
	if Net.is_host():
		var lines: PackedStringArray = []
		for info: Dictionary in Net.local_ips():
			lines.append("%s（%s）" % [info["ip"], info["kind"]])
		var port_note: String = "" if net.room_port() == NetConfig.current().game_port else "　埠 %d（加入時打 IP:%d）" % [net.room_port(), net.room_port()]
		_ip_label.text = "找不到房間的人可以手動輸入：" + "　".join(lines) + port_note
	else:
		_ip_label.text = ""
	for child: Node in _player_list.get_children():
		child.queue_free()
	for id: int in Net.sort_ids(net.players.keys()):
		var label: Label = _text("■ " + Net.player_name(id) + ("（主機）" if id == 1 else "") + ("（你）" if Net.is_local(id) else ""), 22)
		label.add_theme_color_override("font_color", Net.player_color(id))
		_player_list.add_child(label)
	_guest_button.text = "移除 2P" if Net.has_guest() else "＋同一台電腦第二個人（2P 用方向鍵、Enter、右 Ctrl）"
	_refresh_maps()
	var min_players: int = NetConfig.current().min_players
	_start_button.visible = Net.is_host()
	_start_button.disabled = net.players.size() < min_players or net.next_map == ""
	if net.next_map == "":
		_wait_label.text = "net_config.tres 還沒設定「開始玩哪一關」"
	elif not Net.is_host():
		_wait_label.text = "等主機按開始"
	elif net.players.size() < min_players:
		_wait_label.text = "還差 %d 人才能開始" % (min_players - net.players.size())
	else:
		_wait_label.text = ""


## 地圖：主機用選單選（只有一張就不用選），其他人看主機選了哪一張
func _refresh_maps() -> void:
	var next_map: String = Net.instance().next_map
	var list: PackedStringArray = Net.maps() if Net.is_host() else PackedStringArray()
	_map_pick.visible = list.size() > 1
	_map_label.visible = not _map_pick.visible
	_map_label.text = Net.map_name(next_map) if next_map != "" else "（還沒設定）"
	if list != _listed_maps:
		_listed_maps = list
		_map_pick.clear()
		for path: String in list:
			_map_pick.add_item(Net.map_name(path))
	_map_pick.select(_listed_maps.find(next_map))


# ---------------------------------------------------------
# 小工具
# ---------------------------------------------------------

func _column(at: Vector2, width: float) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.position = at
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation", 14)
	add_child(box)
	return box


func _row(parent: Control) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	return row


func _title(value: String) -> Label:
	return _text(value, 44)


func _text(value: String, size: int = 22) -> Label:
	var label: Label = Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	return label


func _button(value: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = value
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(action)
	return button
