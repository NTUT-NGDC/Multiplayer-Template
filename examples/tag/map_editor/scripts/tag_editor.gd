extends LevelEditor
## 鬼抓人的關卡編輯器：打開 map_editor.tscn 按 F6。
## 直接讀寫 levels/名稱.tscn：畫牆、放門、彈跳板、傳送門和出生點、改規則，存了就是一個關卡；
## 手動加在關卡裡的其他節點不會不見，可以跟 Godot 輪流改。
## 「▶ 試玩」是單機（有測試假人，按 2P 的鍵加第二個人）；「開房時用這張」＝大廳按開始進這一關。

enum Tool { WALL, SELECT, DOOR_V, DOOR_H, SPAWN, BOUNCE, PORTAL }
enum Page { MAP, RULES, UI }

## 最多幾個出生點（人比出生點多會自動排開）
const MAX_SPAWNS: int = 16
## 地圖頁右邊的面板
const PANEL_AREA: Rect2 = Rect2(880, 52, 392, 526)

var tag: TagMap:
	get: return map as TagMap

var _door_panel: TagDoorPanel
var _thing_panel: NetGadgetPanel
var _rule_page: NetSettingsPage
var _ui_page: NetUiPage
## 正在拖什麼：{"kind": "door"、"thing" 或 "spawn", "index", "moved"}（沒在拖＝空的）
var _dragging: Dictionary = {}
var _font: Font = ThemeDB.fallback_font
## 上次把鏡頭對準的是哪張地圖、多大（換了才重新對準，上一步不會亂跳）
var _looked: String = ""


func _setup() -> void:
	title = "鬼抓人編輯器"
	maps_dir = "res://examples/tag/levels/"
	cell_size = TagMap.CELL
	grid_only = true
	brush = 8.0
	min_brush = 8.0
	max_brush = 64.0
	brush_step = 8.0
	min_size = Vector2i(20, 14)
	max_size = Vector2i(80, 45)                                   # 畫面 1280×720，再大鏡頭裝不下
	add_tool("牆", true, true)                                     # 順序跟 Tool 一樣
	add_tool("選取")
	add_tool("直的門")
	add_tool("橫的門")
	add_tool("出生點")
	add_tool("彈跳板")
	add_tool("傳送門")
	tool = Tool.WALL
	shape = Shape.RECT


func _new_map() -> Resource:
	var fresh: TagMap = TagMap.new()
	fresh.settings = TagMap.defaults()
	var middle: Vector2 = Vector2(fresh.size * TagMap.CELL) / 2.0
	for i: int in 8:                                              # 出生點：正中間圍一圈
		fresh.spawns.append(TagMap.center_of(TagMap.cell_of(middle + Vector2.RIGHT.rotated(TAU * i / 8.0) * 230.0)))
	return fresh


func check_map() -> String:
	return tag.problem()


func _map_shown() -> void:
	_door_panel.map = tag
	_thing_panel.map = tag
	if _thing_panel.index >= tag.things.size():
		_thing_panel.index = -1
	_thing_panel.refresh()
	_rule_page.map = tag
	_ui_page.map = tag
	if _door_panel.index >= tag.doors.size():
		_door_panel.index = -1
	_door_panel.refresh()
	_rule_page.refresh()
	_ui_page.refresh()
	_camera.use_limits = false                                    # 畫面想移到哪都可以（不夾在地圖範圍裡）
	var key: String = "%s %s" % [tag.map_name, tag.size]
	if key != _looked:                                            # 換了地圖：縮到看得到整張
		_looked = key
		look_at_rect(Rect2(Vector2.ZERO, Vector2(tag.size * TagMap.CELL)), Rect2(0, 46, PANEL_AREA.position.x, 540), 1.0)


func _page_shown(index: int) -> void:
	if index == Page.RULES:
		_rule_page.refresh()
	elif index == Page.UI:
		_ui_page.refresh()


# ---- 畫牆 ----

func _paint(cells: Rect2i) -> void:
	for x: int in range(cells.position.x, cells.end.x):
		for y: int in range(cells.position.y, cells.end.y):
			tag.set_wall(Vector2i(x, y), not _erasing)
	tag.emit_changed()


func _paint_dab(at: Vector2) -> void:
	_paint(brush_cells(at))


func _paint_rect(from: Vector2, to: Vector2) -> void:
	_paint(cells_between(from, to))


func _clear() -> void:
	tag.walls.clear()


# ---- 放門、出生點、選取 ----

func place(cell: Vector2i) -> bool:
	if not tag.is_inside(cell):
		return false
	match tool:
		Tool.SELECT:
			return _grab(cell)
		Tool.DOOR_V, Tool.DOOR_H:
			var found: int = tag.door_at(cell)
			if found >= 0:
				_select_door(found)
				return _grab(cell)
			remember()
			_select_door(tag.add_door(cell, tool == Tool.DOOR_V, 5))
			tag.emit_changed()
			say("放了一扇門（底下的牆拿掉了）；右邊可以改時間")
			return true
		Tool.SPAWN:
			if _spawn_at(cell) >= 0:
				return _grab(cell)
			if tag.spawns.size() >= MAX_SPAWNS:
				say("出生點最多 %d 個（人比出生點多會自動排開）" % MAX_SPAWNS)
				return false
			if tag.is_wall(cell) or tag.door_at(cell) >= 0:
				say("出生點不能放在牆或門上")
				return false
			remember()
			tag.spawns.append(TagMap.center_of(cell))
			tag.emit_changed()
			say("出生點 %d" % tag.spawns.size())
			return true
		Tool.BOUNCE, Tool.PORTAL:
			var kind: String = "bounce" if tool == Tool.BOUNCE else "portal"
			var found: int = tag.thing_at(cell)
			if found >= 0 and tag.things[found]["kind"] == kind:
				return _grab(cell)                                    # 點到同一種：選起來、可以拖
			remember()
			var index: int = tag.add_thing(kind, cell)
			_select_thing(index)
			tag.emit_changed()
			if kind == "portal":
				var group: int = tag.things[index]["values"]["group"]
				var pair: int = tag.things.filter(func(thing: Dictionary) -> bool: return thing["kind"] == "portal" and thing["values"]["group"] == group).size()
				say("放了第 %d 組的傳送門%s" % [group, "，跟另一個接起來了" if pair == 2 else "；再放一個就會接起來"])
			else:
				say("放了一個彈跳板；右邊可以改方向和力道")
			return true
	return false


func unplace(cell: Vector2i) -> bool:
	var spawn: int = _spawn_at(cell)
	if spawn >= 0 and tool != Tool.DOOR_V and tool != Tool.DOOR_H:
		if tag.spawns.size() <= 2:
			say("至少要有 2 個出生點")
			return false
		remember()
		tag.spawns.remove_at(spawn)
		tag.emit_changed()
		return true
	var thing: int = tag.thing_at(cell)
	if thing >= 0 and (tool == Tool.SELECT or tool == Tool.BOUNCE or tool == Tool.PORTAL):
		delete_thing(thing)
		return true
	var door: int = tag.door_at(cell)
	if door >= 0 and tool != Tool.SPAWN:
		delete_door(door)
		return true
	return false


func delete_door(index: int) -> void:
	if index < 0 or index >= tag.doors.size():
		return
	remember()
	tag.doors.remove_at(index)
	_door_panel.index = -1
	tag.emit_changed()
	show_map()
	say("門刪掉了")


func delete_thing(index: int) -> void:
	if index < 0 or index >= tag.things.size():
		return
	remember()
	var kind: String = tag.things[index]["kind"]
	tag.things.remove_at(index)
	_thing_panel.index = -1
	tag.emit_changed()
	show_map()
	say("%s刪掉了" % NetGadgets.NAMES[kind])


func _select_door(index: int) -> void:
	_door_panel.index = index
	_door_panel.refresh()
	if index >= 0:
		_thing_panel.index = -1
		_thing_panel.refresh()


func _select_thing(index: int) -> void:
	_thing_panel.index = index
	_thing_panel.refresh()
	if index >= 0:
		_door_panel.index = -1
		_door_panel.refresh()


## 點到門或出生點：選起來，接著可以拖
func _grab(cell: Vector2i) -> bool:
	var spawn: int = _spawn_at(cell)
	if spawn >= 0:
		_dragging = {"kind": "spawn", "index": spawn, "moved": false}
		return false
	var door: int = tag.door_at(cell)
	if door >= 0:
		_select_door(door)
		_dragging = {"kind": "door", "index": door, "moved": false}
		return false
	var thing: int = tag.thing_at(cell)
	_select_door(-1)
	_select_thing(thing)
	if thing >= 0:
		_dragging = {"kind": "thing", "index": thing, "moved": false, "offset": TagMap.anchor_cell(tag.things[thing]) - cell}
	return false


func _mouse_moved(at: Vector2) -> void:
	if _dragging.is_empty() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_dragging = {}
		return
	var cell: Vector2i = cell_at(at)
	if not tag.is_inside(cell):
		return
	var index: int = _dragging["index"]
	if _dragging["kind"] == "spawn":
		if TagMap.cell_of(tag.spawns[index]) == cell or tag.is_wall(cell) or tag.door_at(cell) >= 0:
			return
		if not _dragging["moved"]:
			remember()
			_dragging["moved"] = true
		tag.spawns[index] = TagMap.center_of(cell)
	elif _dragging["kind"] == "thing":
		var thing: Dictionary = tag.things[index]
		var to: Vector2i = cell + _dragging["offset"]
		if TagMap.anchor_cell(thing) == to:
			return
		if not _dragging["moved"]:
			remember()
			_dragging["moved"] = true
		tag.move_thing(thing, to)
	else:
		var door: Dictionary = tag.doors[index]
		if TagMap.cell_of(TagMap.door_rect(door).get_center()) == cell:
			return
		if not _dragging["moved"]:
			remember()
			_dragging["moved"] = true
		tag.move_door(door, cell)
		tag.open_doorway(door)
	tag.emit_changed()


func release(at: Vector2) -> void:
	_dragging = {}
	super(at)


## 這一格是第幾個出生點（沒有＝-1）
func _spawn_at(cell: Vector2i) -> int:
	for i: int in tag.spawns.size():
		if TagMap.cell_of(tag.spawns[i]) == cell:
			return i
	return -1


# ---- 畫出來 ----

func _draw_map(canvas: Node2D) -> void:
	var arena: Dictionary = tag.settings.get("Arena", {})
	var wall_color: Color = arena.get("wall_color", Color(0.42, 0.45, 0.52))
	var area: Rect2 = Rect2(Vector2.ZERO, Vector2(tag.size * TagMap.CELL))
	canvas.draw_rect(area, arena.get("floor_color", Color(0.17, 0.19, 0.23)))
	var t: float = TagMap.CELL
	for rect: Rect2 in [Rect2(0, 0, area.size.x, t), Rect2(0, area.size.y - t, area.size.x, t), Rect2(0, 0, t, area.size.y), Rect2(area.size.x - t, 0, t, area.size.y)]:
		canvas.draw_rect(rect, wall_color)
	for rect: Rect2 in tag.wall_rects():
		canvas.draw_rect(rect, wall_color)
	for i: int in tag.doors.size():
		var door: Dictionary = tag.doors[i]
		var rect: Rect2 = TagMap.door_rect(door)
		var color: Color = door["values"].get("color", Color(0.62, 0.42, 0.24))
		canvas.draw_rect(rect, color if int(door["values"].get("start_state", 0)) == 1 else Color(color, 0.45))
		canvas.draw_rect(rect, Color.WHITE if i == _door_panel.index and page == Page.MAP else color.darkened(0.4), false, 2.0)
	NetGadgets.draw_links(canvas, tag.things, TagMap.thing_rect)
	for i: int in tag.things.size():
		var rect: Rect2 = TagMap.thing_rect(tag.things[i])
		NetGadgets.draw(canvas, tag.things[i], rect, _font)
		if i == _thing_panel.index and page == Page.MAP:
			canvas.draw_rect(rect.grow(2), Color.WHITE, false, 2.0)
	for i: int in tag.spawns.size():
		var at: Vector2 = tag.spawns[i]
		canvas.draw_circle(at, 14.0, Color(0.3, 0.75, 1.0, 0.85))
		var text: String = str(i + 1)
		var width: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		canvas.draw_string(_font, at + Vector2(-width / 2.0, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.BLACK)


# ---- 存檔、試玩 ----

func _path_of(text: String) -> String:
	return maps_dir + text.validate_filename() + ".tscn"


func _write(path: String) -> Error:
	return tag.write(path)


func _read(path: String) -> Resource:
	return TagMap.read(path)


func _before_test() -> void:
	play_scene = tag.packed(_path_of(saved_name))


## 開房時（大廳按「開始」）進哪一關
## 開房時用的那張不給刪（不然大廳按開始會找不到關卡）
func _can_delete_map(path: String) -> String:
	if path == NetConfig.current().first_map():
		return "開房時用這張；先讀另一張按「開房時用這張」，再回來刪"
	return ""


func use_for_hosting() -> void:
	var path: String = _path_of(saved_name)
	if is_dirty() or not ResourceLoader.exists(path):
		say("先存檔，才能設成開房時用的")
		return
	var config: NetConfig = NetConfig.current()
	config.put_first(path)                                        # 排第一張（大廳預設選它），清單裡其他的留著
	config.maps_dir = maps_dir                                    # 大廳可以選這個資料夾裡的其他地圖
	config.min_players = 2
	config.max_players = 16                                       # 別的範例（一起過關 2～4 人）改過的話改回來
	var error: Error = ResourceSaver.save(config, NetConfig.PATH)
	if error != OK:
		say("改不了：%s（匯出的遊戲不能改，要在 Godot 編輯器裡按 F6）" % error_string(error))
		return
	say("開房時會用：%s" % path.get_file())


# ---- 介面 ----

func _build_rows() -> void:
	var row: HBoxContainer = add_row(592)
	add_tool_buttons(row)
	add_shape_buttons(row, false, [Shape.BRUSH, Shape.RECT])
	row = add_row(626)
	add_file_controls(row)
	add_size_boxes(row)


func _build_pages() -> void:
	add_page("地圖", null, Rect2(), "牆：左鍵畫、右鍵擦｜門、彈跳板、傳送門、出生點：左鍵放、右鍵拿掉、拖著移動｜點到的在右邊改｜移動畫面：WASD、按住中鍵拖曳；Ctrl＋滾輪縮放")
	_door_panel = TagDoorPanel.new()
	_door_panel.name = "DoorPanel"
	_door_panel.will_change.connect(remember)
	_door_panel.delete_pressed.connect(func() -> void: delete_door(_door_panel.index))
	add_panel(_door_panel, PANEL_AREA, _map_tools)
	_door_panel.visible = false
	_thing_panel = NetGadgetPanel.new()
	_thing_panel.name = "ThingPanel"
	_thing_panel.will_change.connect(remember)
	_thing_panel.delete_pressed.connect(func() -> void: delete_thing(_thing_panel.index))
	add_panel(_thing_panel, PANEL_AREA, _map_tools)
	_thing_panel.visible = false
	_rule_page = _settings_page("RulePage", NetSettingsPage.without(TagMap.SETTINGS, TagMap.UI_SETTINGS))
	_rule_page.titles = {"TagRules": "規則（鬼抓人、炸彈、速度）", "NetRound": "一局", "Frost": "寒氣（出局的人放的）", "PlayerSpawner": "測試"}
	_rule_page.labels = {"mode": "規則", "test_dummies": "單機測試假人"}
	_rule_page.breaks = ["bomb_count", "runner_speed"]
	add_page("規則", _rule_page, Rect2(64, 48, 1196, 640), "跟關卡一起存；滑鼠停在名字上看說明")
	_ui_page = NetUiPage.new()
	_ui_page.name = "UIPage"
	_ui_page.template = TagMap.TEMPLATE
	_ui_page.items = TagMap.UI_ITEMS
	_ui_page.map_fields = NetSettingsPage.without(TagMap.UI_SETTINGS, NetUiPage.fields_in(TagMap.UI_ITEMS))
	_ui_page.titles = {"Arena": "顏色"}
	_ui_page.labels = {"show_timer": "顯示剩幾秒"}
	_ui_page.level = func() -> Node:
		var path: String = _path_of(saved_name)
		return tag.build(path if ResourceLoader.exists(path) else TagMap.TEMPLATE)
	_ui_page.will_change.connect(remember)
	add_page("介面", _ui_page, Rect2(64, 48, 1196, 640), "點畫面上的介面來改；跟關卡一起存")


func _settings_page(node_name: String, sections: Dictionary) -> NetSettingsPage:
	var settings_page: NetSettingsPage = NetSettingsPage.new()
	settings_page.name = node_name
	settings_page.template = TagMap.TEMPLATE
	settings_page.sections = sections
	settings_page.will_change.connect(remember)
	return settings_page


## 存的就是關卡，不用「做成關卡」；換成「開房時用這張」
func _build_top(row: Control) -> void:
	row.add_child(VSeparator.new())
	add_button(row, "開房時用這張", use_for_hosting).tooltip_text = "大廳預設選這一張（排到 net_config.tres「地圖」的第一張）"
