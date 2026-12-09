extends LevelEditor
## 一起過關的關卡編輯器：打開 map_editor.tscn 按 F6。
## 直接讀寫 levels/名稱.tscn：畫地形、放機關和出生點、改規則，存了就是一個關卡；
## 手動加在關卡裡的其他節點不會不見，可以跟 Godot 輪流改。
## 「▶ 試玩」是單機（有 1 個測試假人，按 2P 的鍵加第二個人）；「開房時用這張」＝大廳按開始進這一關（2～4 人）。

enum Tool { GROUND, SELECT, SPAWN, GOAL, CHECKPOINT, PLATE, GATE_V, GATE_H, ENEMY, COIN, BOUNCE, PORTAL, BOX, BIG_BOX }
enum Page { MAP, RULES, UI }

## 工具 → 放的機關
const TOOL_KINDS: Dictionary[int, String] = {Tool.GOAL: "goal", Tool.CHECKPOINT: "checkpoint", Tool.PLATE: "plate", Tool.GATE_V: "gate", Tool.GATE_H: "gate", Tool.ENEMY: "enemy", Tool.COIN: "coin", Tool.BOUNCE: "bounce", Tool.PORTAL: "portal", Tool.BOX: "box", Tool.BIG_BOX: "big_box"}
## 最多幾個出生點（這個範例 2～4 人）
const MAX_SPAWNS: int = 4
## 地圖頁右邊的面板
const PANEL_AREA: Rect2 = Rect2(900, 52, 372, 526)

var coop: CoopMap:
	get: return map as CoopMap

var _thing_panel: CoopThingPanel
var _rule_page: NetSettingsPage
var _ui_page: NetUiPage
## 正在拖什麼：{"kind": "thing" 或 "spawn", "index", "moved"}（沒在拖＝空的）
var _dragging: Dictionary = {}
## 新的壓力板用哪一組（最後選到、放的門那一組）
var _group: int = 1
var _font: Font = ThemeDB.fallback_font
## 上次把鏡頭對準的是哪張地圖、多大（換了才重新對準，上一步不會亂跳）
var _looked: String = ""


func _setup() -> void:
	title = "一起過關編輯器"
	maps_dir = "res://examples/coop/levels/"
	cell_size = CoopMap.CELL
	grid_only = true
	brush = 8.0
	min_brush = 8.0
	max_brush = 64.0
	brush_step = 8.0
	min_size = Vector2i(40, 20)
	max_size = Vector2i(480, 90)
	add_tool("地形", true, true)                                   # 順序跟 Tool 一樣
	add_tool("選取")
	add_tool("出生點")
	add_tool("終點")
	add_tool("重生旗")
	add_tool("壓力板")
	add_tool("直的門")
	add_tool("橫的門")
	add_tool("巡邏怪")
	add_tool("金幣")
	add_tool("彈跳板")
	add_tool("傳送門")
	add_tool("箱子")
	add_tool("大箱子")
	tool = Tool.GROUND
	shape = Shape.RECT


func _new_map() -> Resource:
	var fresh: CoopMap = CoopMap.new()
	fresh.size = Vector2i(120, 45)
	fresh.settings = CoopMap.defaults()
	for x: int in range(1, fresh.size.x - 1):                    # 一條地板
		for y: int in range(40, fresh.size.y):
			fresh.walls[Vector2i(x, y)] = true
	for i: int in 4:
		fresh.spawns.append(CoopMap.center_of(Vector2i(4 + i * 3, 38)))
	fresh.add_thing("goal", Vector2i(fresh.size.x - 8, 39))
	return fresh


func check_map() -> String:
	return coop.problem()


func _map_shown() -> void:
	_thing_panel.map = coop
	_rule_page.map = coop
	_ui_page.map = coop
	if _thing_panel.index >= coop.things.size():
		_thing_panel.index = -1
	_thing_panel.refresh()
	_rule_page.refresh()
	_ui_page.refresh()
	_camera.use_limits = false                                    # 畫面想移到哪都可以（不夾在地圖範圍裡）
	var key: String = "%s %s" % [coop.map_name, coop.size]
	if key != _looked:                                            # 換了地圖：縮到看得到整張
		_looked = key
		look_at_rect(Rect2(Vector2.ZERO, Vector2(coop.size * CoopMap.CELL)), Rect2(0, 46, PANEL_AREA.position.x, 540), 1.0)


func _page_shown(index: int) -> void:
	if index == Page.RULES:
		_rule_page.refresh()
	elif index == Page.UI:
		_ui_page.refresh()


# ---- 畫地形 ----

func _paint(cells: Rect2i) -> void:
	for x: int in range(cells.position.x, cells.end.x):
		for y: int in range(cells.position.y, cells.end.y):
			coop.set_wall(Vector2i(x, y), not _erasing)
	coop.emit_changed()


func _paint_dab(at: Vector2) -> void:
	_paint(brush_cells(at))


func _paint_rect(from: Vector2, to: Vector2) -> void:
	_paint(cells_between(from, to))


func _clear() -> void:
	coop.walls.clear()


# ---- 放機關、出生點、選取 ----

func place(cell: Vector2i) -> bool:
	if not coop.is_inside(cell):
		return false
	match tool:
		Tool.SELECT:
			return _grab(cell)
		Tool.SPAWN:
			if _spawn_at(cell) >= 0:
				return _grab(cell)
			if coop.spawns.size() >= MAX_SPAWNS:
				say("出生點最多 %d 個（這個範例 2～4 人）" % MAX_SPAWNS)
				return false
			if coop.is_wall(cell):
				say("出生點不能放在地形裡")
				return false
			remember()
			coop.spawns.append(CoopMap.center_of(cell))
			coop.emit_changed()
			say("出生點 %d" % coop.spawns.size())
			return true
		Tool.GOAL:
			var goal: Dictionary = coop.goal()
			remember()
			if goal.is_empty():
				_select(coop.add_thing("goal", cell))
			else:
				coop.move_thing(goal, cell)
				_select(coop.things.find(goal))
			coop.emit_changed()
			say("終點搬到這裡（只有一個）")
			return true
	var found: int = coop.thing_at(cell)
	if found >= 0 and coop.things[found]["kind"] == TOOL_KINDS[tool]:
		return _grab(cell)                                        # 點到同一種：選起來、可以拖
	remember()
	var index: int = coop.add_thing(TOOL_KINDS[tool], cell, tool == Tool.GATE_V)
	var thing: Dictionary = coop.things[index]
	match tool:
		Tool.GATE_V, Tool.GATE_H:
			_group = coop.free_group()
			thing["values"]["group"] = _group
			say("放了第 %d 組的門（底下的地形拿掉了）；接著放的壓力板會是同一組" % _group)
		Tool.PLATE:
			thing["values"]["group"] = _group
			say("放了第 %d 組的壓力板；右邊可以改組" % _group)
		Tool.PORTAL:
			thing["values"]["group"] = NetGadgets.free_portal_group(coop.things.filter(func(other: Dictionary) -> bool: return other != thing))
			var pair: int = coop.things.filter(func(other: Dictionary) -> bool: return other["kind"] == "portal" and other["values"]["group"] == thing["values"]["group"]).size()
			say("放了第 %d 組的傳送門%s" % [thing["values"]["group"], "，跟另一個接起來了" if pair == 2 else "；再放一個就會接起來"])
		_:
			say("放了一個%s" % CoopMap.NAMES[thing["kind"]])
	_select(index)
	coop.emit_changed()
	return true


func unplace(cell: Vector2i) -> bool:
	var spawn: int = _spawn_at(cell)
	if spawn >= 0 and (tool == Tool.SPAWN or tool == Tool.SELECT):
		if coop.spawns.size() <= 2:
			say("至少要有 2 個出生點")
			return false
		remember()
		coop.spawns.remove_at(spawn)
		coop.emit_changed()
		return true
	var found: int = coop.thing_at(cell)
	if found >= 0 and tool != Tool.SPAWN:
		return delete_thing(found)
	return false


func delete_thing(index: int) -> bool:
	if index < 0 or index >= coop.things.size():
		return false
	if coop.things[index]["kind"] == "goal":
		say("終點不能刪（用「終點」工具搬到別的地方）")
		return false
	remember()
	var kind: String = coop.things[index]["kind"]
	coop.things.remove_at(index)
	_thing_panel.index = -1
	coop.emit_changed()
	show_map()
	say("%s刪掉了" % CoopMap.NAMES[kind])
	return true


func _select(index: int) -> void:
	_thing_panel.index = index
	_thing_panel.refresh()
	if index >= 0 and coop.things[index]["values"].has("group"):
		_group = coop.things[index]["values"]["group"]


## 點到機關或出生點：選起來，接著可以拖
func _grab(cell: Vector2i) -> bool:
	var spawn: int = _spawn_at(cell)
	if spawn >= 0:
		_dragging = {"kind": "spawn", "index": spawn, "moved": false}
		return false
	var found: int = coop.thing_at(cell)
	_select(found)
	if found >= 0:
		_dragging = {"kind": "thing", "index": found, "moved": false, "offset": CoopMap.anchor_cell(coop.things[found]) - cell}
	return false


func _mouse_moved(at: Vector2) -> void:
	if _dragging.is_empty() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_dragging = {}
		return
	var cell: Vector2i = cell_at(at)
	if not coop.is_inside(cell):
		return
	var index: int = _dragging["index"]
	if _dragging["kind"] == "spawn":
		if CoopMap.cell_of(coop.spawns[index]) == cell or coop.is_wall(cell):
			return
		_start_drag()
		coop.spawns[index] = CoopMap.center_of(cell)
	else:
		var thing: Dictionary = coop.things[index]
		var to: Vector2i = cell + _dragging["offset"]
		if CoopMap.anchor_cell(thing) == to:
			return
		_start_drag()
		coop.move_thing(thing, to)
		coop.open_doorway(thing)
	coop.emit_changed()


func _start_drag() -> void:
	if not _dragging["moved"]:
		remember()
		_dragging["moved"] = true


func release(at: Vector2) -> void:
	_dragging = {}
	super(at)


## 這一格是第幾個出生點（沒有＝-1）
func _spawn_at(cell: Vector2i) -> int:
	for i: int in coop.spawns.size():
		if CoopMap.cell_of(coop.spawns[i]) == cell:
			return i
	return -1


# ---- 畫出來 ----

func _draw_map(canvas: Node2D) -> void:
	var colors: Dictionary = coop.settings.get("Ground", {})
	var ground_color: Color = colors.get("ground_color", Color(0.45, 0.38, 0.3))
	var area: Rect2 = Rect2(Vector2.ZERO, Vector2(coop.size * CoopMap.CELL))
	var t: float = CoopMap.CELL
	canvas.draw_rect(area, colors.get("sky_color", Color(0.16, 0.2, 0.28)))
	canvas.draw_rect(Rect2(0, 0, t, area.size.y), ground_color)
	canvas.draw_rect(Rect2(area.size.x - t, 0, t, area.size.y), ground_color)
	for rect: Rect2 in coop.wall_rects():
		canvas.draw_rect(rect, ground_color)
		canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), ground_color.lightened(0.3))
	canvas.draw_line(Vector2(0, area.size.y), Vector2(area.size.x, area.size.y), Color(1, 0.4, 0.3, 0.6), 2.0)   # 掉出這條線就死
	_draw_links(canvas)
	NetGadgets.draw_links(canvas, coop.things, CoopMap.thing_rect)
	for i: int in coop.things.size():
		_draw_thing(canvas, coop.things[i], i == _thing_panel.index and page == Page.MAP)
	for i: int in coop.spawns.size():
		var at: Vector2 = coop.spawns[i]
		canvas.draw_rect(Rect2(at - Vector2(13, 13), Vector2(26, 26)), Color(0.3, 0.75, 1.0, 0.85))
		_text(canvas, at + Vector2(0, 5), str(i + 1), Color.BLACK)


## 壓力板到同一組的門畫一條線
func _draw_links(canvas: Node2D) -> void:
	for plate: Dictionary in coop.things:
		if plate["kind"] != "plate":
			continue
		for gate: Dictionary in coop.things:
			if gate["kind"] == "gate" and gate["values"]["group"] == plate["values"]["group"]:
				var color: Color = CoopGate.group_color(plate["values"]["group"])
				canvas.draw_dashed_line(CoopMap.thing_rect(plate).get_center(), CoopMap.thing_rect(gate).get_center(), Color(color, 0.6), 2.0, 8.0)


func _draw_thing(canvas: Node2D, thing: Dictionary, selected: bool) -> void:
	var rect: Rect2 = CoopMap.thing_rect(thing)
	var values: Dictionary = thing["values"]
	match thing["kind"]:
		"gate":
			var color: Color = CoopGate.group_color(values["group"])
			canvas.draw_rect(rect, color.darkened(0.3))
			canvas.draw_rect(rect, color.darkened(0.6), false, 2.0)
			_text(canvas, rect.get_center() + Vector2(0, 5), str(values["group"]), Color.BLACK)
		"plate":
			var color: Color = CoopGate.group_color(values["group"])
			var plate: Rect2 = Rect2(rect.position.x, rect.end.y - 8, rect.size.x, 8)
			canvas.draw_rect(plate, color)
			var needed: int = int(values.get("needed", 1))
			_text(canvas, rect.get_center() + Vector2(0, -8), str(values["group"]) + ("（%d 人）" % needed if needed > 1 else ""), color)
		"checkpoint":
			var top: float = rect.position.y + 4.0
			canvas.draw_line(Vector2(rect.position.x + 10, rect.end.y), Vector2(rect.position.x + 10, top), Color(0.85, 0.85, 0.85), 3.0)
			canvas.draw_colored_polygon([Vector2(rect.position.x + 11, top), Vector2(rect.position.x + 32, top + 10), Vector2(rect.position.x + 11, top + 20)], Color(0.35, 0.9, 0.45))
		"enemy":
			canvas.draw_rect(rect, Color(0.9, 0.3, 0.3))
			var facing: float = 1.0 if int(values["start_direction"]) == 1 else -1.0
			var middle: Vector2 = rect.get_center()
			canvas.draw_line(middle - Vector2(facing * 8, 0), middle + Vector2(facing * 8, 0), Color.WHITE, 3.0)    # 往哪走
			canvas.draw_line(middle + Vector2(facing * 8, 0), middle + Vector2(facing * 2, -6), Color.WHITE, 3.0)
			canvas.draw_line(middle + Vector2(facing * 8, 0), middle + Vector2(facing * 2, 6), Color.WHITE, 3.0)
		"goal":
			canvas.draw_rect(rect, Color(1, 0.85, 0.3, 0.25))
			canvas.draw_rect(rect, Color(1, 0.85, 0.3), false, 2.0)
			_text(canvas, rect.get_center() + Vector2(0, 5), "終點", Color(1, 0.85, 0.3))
		"box":
			canvas.draw_rect(rect, Color(0.68, 0.48, 0.3))
			canvas.draw_rect(rect, Color(0.4, 0.27, 0.16), false, 2.0)
			_text(canvas, rect.get_center() + Vector2(0, 5), "箱子", Color.WHITE)
		"big_box":
			canvas.draw_rect(rect, Color(0.55, 0.36, 0.28))
			canvas.draw_rect(rect, Color(0.32, 0.2, 0.15), false, 2.0)
			var box_label: String = str(values.get("label", ""))
			if box_label.is_empty():
				box_label = "大箱子"
			var needed_count: int = int(values.get("players_needed", 2))
			if needed_count > 1:
				box_label += "（%d 人）" % needed_count
			_text(canvas, rect.get_center() + Vector2(0, 5), box_label, Color.WHITE)
		_:
			NetGadgets.draw(canvas, thing, rect, _font)
	if selected:
		canvas.draw_rect(rect.grow(2), Color.WHITE, false, 2.0)


func _text(canvas: Node2D, at: Vector2, text: String, color: Color) -> void:
	var width: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	canvas.draw_string(_font, at - Vector2(width / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


# ---- 存檔、試玩 ----

func _path_of(text: String) -> String:
	return maps_dir + text.validate_filename() + ".tscn"


func _write(path: String) -> Error:
	return coop.write(path)


func _read(path: String) -> Resource:
	return CoopMap.read(path)


func _before_test() -> void:
	play_scene = coop.packed(_path_of(saved_name))


## 開房時（大廳按「開始」）進哪一關；這個範例 2～4 人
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
	config.max_players = MAX_SPAWNS
	var error: Error = ResourceSaver.save(config, NetConfig.PATH)
	if error != OK:
		say("改不了：%s（匯出的遊戲不能改，要在 Godot 編輯器裡按 F6）" % error_string(error))
		return
	say("開房時會用：%s（2～4 人）" % path.get_file())


# ---- 介面 ----

func _build_rows() -> void:
	var row: HBoxContainer = add_row(592)
	add_tool_buttons(row)
	add_shape_buttons(row, false, [Shape.BRUSH, Shape.RECT])
	row = add_row(626)
	add_file_controls(row)
	add_size_boxes(row)


func _build_pages() -> void:
	add_page("地圖", null, Rect2(), "地形：左鍵畫、右鍵擦｜機關、金幣、出生點：左鍵放、右鍵拿掉、拖著移動｜點機關在右邊改數值｜移動畫面：WASD、按住中鍵拖曳；Ctrl＋滾輪縮放")
	_thing_panel = CoopThingPanel.new()
	_thing_panel.name = "ThingPanel"
	_thing_panel.will_change.connect(remember)
	_thing_panel.delete_pressed.connect(func() -> void: delete_thing(_thing_panel.index))
	add_panel(_thing_panel, PANEL_AREA, _map_tools)
	_thing_panel.visible = false
	_rule_page = _settings_page("RulePage", NetSettingsPage.without(CoopMap.SETTINGS, CoopMap.UI_SETTINGS))
	_rule_page.titles = {"Chain": "鏈子（玩家兩兩綁在一起）", "Respawner": "掉下去、被怪碰到", "NetRound": "一局", "CoopRules": "過關", "PlayerSpawner": "測試", "ScoreBoard": "分數（撿金幣加分；排行榜在介面頁打開）"}
	_rule_page.labels = {"enabled": "綁在一起", "test_dummies": "單機測試假人"}
	add_page("規則", _rule_page, Rect2(64, 48, 1196, 640), "跟關卡一起存；滑鼠停在名字上看說明")
	_ui_page = NetUiPage.new()
	_ui_page.name = "UIPage"
	_ui_page.template = CoopMap.TEMPLATE
	_ui_page.items = CoopMap.UI_ITEMS
	_ui_page.map_fields = NetSettingsPage.without(CoopMap.UI_SETTINGS, NetUiPage.fields_in(CoopMap.UI_ITEMS))
	_ui_page.titles = {"Ground": "顏色"}
	_ui_page.labels = {"show_timer": "顯示剩幾秒", "show_board": "顯示排行榜"}
	_ui_page.level = func() -> Node:
		var path: String = _path_of(saved_name)
		return coop.build(path if ResourceLoader.exists(path) else CoopMap.TEMPLATE)
	_ui_page.will_change.connect(remember)
	add_page("介面", _ui_page, Rect2(64, 48, 1196, 640), "點畫面上的介面來改；跟關卡一起存")


func _settings_page(node_name: String, sections: Dictionary) -> NetSettingsPage:
	var settings_page: NetSettingsPage = NetSettingsPage.new()
	settings_page.name = node_name
	settings_page.template = CoopMap.TEMPLATE
	settings_page.sections = sections
	settings_page.will_change.connect(remember)
	return settings_page


## 存的就是關卡，不用「做成關卡」；換成「開房時用這張」
func _build_top(row: Control) -> void:
	row.add_child(VSeparator.new())
	add_button(row, "開房時用這張", use_for_hosting).tooltip_text = "大廳預設選這一張（排到 net_config.tres「地圖」的第一張，人數 2～4）"
