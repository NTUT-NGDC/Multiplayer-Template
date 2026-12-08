class_name NetUiPage
extends PanelContainer
## 關卡編輯器的「介面」頁：左邊是遊戲畫面（1280×720 縮小），點介面選取、拖著移動、拖四個角或四邊改大小；
## 右邊改選到的那個（文字、字大小、顏色、面板底色、圖片、要不要顯示）；什麼都沒選時改整體主題（字型、面板樣子）。
## 改的東西跟地圖一起存（map.ui，見 NetUiLayout）。
##
## 用法（編輯器的 _build_pages()）：
##   var page := NetUiPage.new()
##   page.template = "res://…/levels/我的關卡.tscn"           # 從這個場景讀欄位的樣子
##   page.items = {"HUD/Hint": {"name": "提示", "hide": true, "fields": {"HUD": ["hint_seconds"]}}}
##   page.map_fields = {"Arena": ["floor_color"]}            # 什麼都沒選時右邊顯示的（整張地圖的）
##   page.level = func() -> Node: return my_map.build(路徑)   # 做出關卡（不放進場景樹）
##   page.will_change.connect(remember)
##   add_page("介面", page, Rect2(64, 48, 1196, 640))
## items 每一個可以有："name"（右邊的標題）、"text"（可以改字）、"hide"（可以隱藏）、
##   "fields"（{節點: [欄位]}，改的是地圖的 settings）、"sample"（畫面上顯示的範例字，遊戲裡才會有字的用）、
##   "popup"（平常不會出現的，例如結果框：選到才顯示，免得蓋住別的）
## 地圖（map）要有 settings 和 ui；在 _map_shown() 設 page.map、呼叫 page.refresh()。

## 要改之前（編輯器記上一步）
signal will_change()

## 畫面縮小成幾倍
const SCALE: float = 0.68
const SCREEN: Vector2 = Vector2(1280, 720)
## 拖的時候對齊幾像素（按住 Shift 不對齊）
const SNAP: float = 8.0
## 改大小的方塊多大（畫面上的像素）
const HANDLE: float = 10.0

## 從哪個場景讀欄位的樣子
var template: String = ""
## 可以改的介面：路徑 → 設定（見最上面）
var items: Dictionary = {}
## 什麼都沒選時右邊顯示的：節點 → 欄位
var map_fields: Dictionary = {}
## map_fields 每一段的標題
var titles: Dictionary = {}
## 欄位的名字（註解第一句不適合的）：欄位 → 名字
var labels: Dictionary = {}
## 做出關卡（不放進場景樹）
var level: Callable
## 正在改的地圖（要有 settings、ui）
var map: Resource
var say: Callable = func(_text: String) -> void: pass
## 選到的介面（路徑；沒選＝空的）
var selected: String = ""

var _viewport: SubViewport
var _screen: Control
var _overlay: Control
var _title: Label
var _grid: GridContainer
## 什麼都沒選時：全部介面的清單（點名字選）
var _list: VBoxContainer
var _delete_button: Button
## 路徑 → 畫面上的那一份
var _copies: Dictionary = {}
## 節點 → 拿來讀欄位的樣本
var _samples: Dictionary = {}
## 看不到的時候換了地圖：下次出現再重做畫面
var _stale: bool = false
## 正在拖：{"path", "edge"（拖哪個把手，Vector2i(-1～1, -1～1)；(0, 0)＝移動）, "from"（滑鼠開始的位置）, "start"（開始的 offsets）}
var _drag: Dictionary = {}
## 整體主題現在的樣子（refresh 時讀）
var _theme_now: Dictionary = {}


func _ready() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	add_child(page)
	var tools: HBoxContainer = HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	page.add_child(tools)
	_tool_button(tools, "＋文字", func() -> void: add_item("text"))
	_tool_button(tools, "＋面板", func() -> void: add_item("panel"))
	_tool_button(tools, "＋圖片", func() -> void: add_item("image"))
	_delete_button = _tool_button(tools, "刪除", delete_selected)
	_delete_button.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))
	var tip: Label = Label.new()
	tip.text = "點介面選取｜拖著移動、拖角或邊改大小（按住 Shift 不對齊）｜點空白的地方改整體主題（字型、面板樣子）"
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	tools.add_child(tip)
	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	page.add_child(body)
	body.add_child(_make_preview())
	body.add_child(_make_side())
	_load_samples()
	visibility_changed.connect(func() -> void:
		if visible and _stale:
			refresh())


func _exit_tree() -> void:
	for node: Node in _samples.values():
		node.free()
	_samples.clear()


func commit() -> void:
	LevelEditorForm.commit(self)


## 換了地圖、上一步：重新做畫面
func refresh() -> void:
	if not visible:
		_stale = true
		return
	_stale = false
	for copy: Node in _copies.values():
		_screen.remove_child(copy)
		copy.queue_free()
	_copies.clear()
	_drag.clear()
	if map == null or not level.is_valid():
		_show_side()
		return
	var root: Node = level.call()
	NetUiLayout.ensure_round_ui(root)
	_theme_now = NetUiLayout.theme_values(NetUiLayout.current_theme(root))
	var paths: Array = items.keys()
	for path: String in NetUiLayout.added_paths(root):
		paths.append(path)
	for path: String in paths:
		var node: Control = root.get_node_or_null(path) as Control
		if node == null:
			continue
		var copy: Control = node.duplicate(0) as Control              # 不帶程式：畫面上只是樣子，不會動
		copy.visible = true
		copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_screen.add_child(copy)
		copy.item_rect_changed.connect(_overlay.queue_redraw)          # 大小自己變了（字變多、剛顯示）也要重畫框
		var sample: String = items.get(path, {}).get("sample", "")
		if sample != "" and copy.get("text") == "":
			copy.set("text", sample)
		_copies[path] = copy
		_dim(path)
	root.free()
	_show_popups()
	if not _copies.has(selected):
		selected = ""
	_show_side()


## items 裡面全部的 "fields"（節點 → 欄位），例：整張地圖的＝NetSettingsPage.without(介面的全部, fields_in(items))
static func fields_in(all_items: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for config: Dictionary in all_items.values():
		var fields: Dictionary = config.get("fields", {})
		for path: String in fields:
			result[path] = (result.get(path, []) as Array) + (fields[path] as Array)
	return result


## 是不是自己加的（可以刪）
func is_added(path: String) -> bool:
	return not items.has(path)


## 選一個（空的＝不選）
func select(path: String) -> void:
	commit()
	selected = path if _copies.has(path) else ""
	_show_popups()
	_show_side()


## 「popup」的（結果框這種）只有選到才顯示
func _show_popups() -> void:
	for path: String in _copies:
		if items.get(path, {}).get("popup", false):
			(_copies[path] as Control).visible = path == selected


## 加一個文字、面板或圖片（kind＝"text"、"panel"、"image"），放在畫面正中間
func add_item(kind: String) -> void:
	if map == null:
		return
	will_change.emit()
	var ui: Dictionary = map.get("ui")
	var root: Node = level.call()
	var path: String = NetUiLayout.free_path(root, ui, kind)
	root.free()
	var entry: Dictionary = NetUiLayout.new_entry(kind, Vector2.ZERO)
	var offsets: Vector4 = entry["offsets"]
	var at: Vector2 = ((SCREEN - Vector2(offsets.z, offsets.w)) / 2.0).snapped(Vector2(SNAP, SNAP))
	entry["offsets"] = offsets + Vector4(at.x, at.y, at.x, at.y)
	ui[path] = entry
	map.emit_changed()
	selected = path
	refresh()
	say.call("加了「%s」：拖著移動，右邊改%s" % [path.get_file(), "圖片" if kind == "image" else "字和顏色"])


## 刪掉選到的（只能刪自己加的；內建的用「顯示」關掉）
func delete_selected() -> void:
	if selected == "" or not is_added(selected):
		say.call("這是內建的介面，不能刪；不想要的話把右邊的「顯示」關掉")
		return
	will_change.emit()
	var ui: Dictionary = map.get("ui")
	if ui.get(selected, {}).has("_add"):
		ui.erase(selected)                                          # 還沒存過：直接拿掉
	else:
		ui[selected] = {"_delete": true}                             # 存過了：存檔時從關卡拿掉
	say.call("刪掉了「%s」" % selected.get_file())
	selected = ""
	map.emit_changed()
	refresh()


## 改選到的介面（key 見 NetUiLayout）
func set_prop(path: String, key: String, value: Variant) -> void:
	var ui: Dictionary = map.get("ui")
	var entry: Dictionary = (ui.get(path, {}) as Dictionary).duplicate()
	if entry.get(key) == value and entry.has(key):
		return
	will_change.emit()
	entry[key] = value
	ui[path] = entry
	if _copies.has(path):
		var copy: Control = _copies[path]
		NetUiLayout.set_props(copy, {key: value})
		copy.visible = true
		_dim(path)
		_show_popups()
	map.emit_changed()
	_overlay.queue_redraw()


## 改整體主題（key 見 NetUiLayout 的 "_theme"；"_reset"＝回到預設）；畫面重做
func set_theme_prop(key: String, value: Variant) -> void:
	if map == null or (_theme_now.get(key) == value and key != "_reset"):
		return
	will_change.emit()
	var ui: Dictionary = map.get("ui")
	var values: Dictionary = (ui.get(NetUiLayout.THEME_KEY, {}) as Dictionary).duplicate()
	if key == "_reset":
		values = {"_reset": true}
	else:
		values[key] = value
	ui[NetUiLayout.THEME_KEY] = values
	map.emit_changed()
	var keep: String = selected
	refresh()
	selected = keep if _copies.has(keep) else ""
	_show_side()


## 改地圖的 settings（節點、欄位）；改了字的（例如提示的文字）畫面重做
func set_setting(path: String, field: String, value: Variant) -> void:
	var settings: Dictionary = map.get("settings")
	if not settings.has(path) or settings[path].get(field) == value:
		return
	will_change.emit()
	settings[path][field] = value
	map.emit_changed()
	if typeof(value) == TYPE_STRING:
		var keep: String = selected
		refresh()
		selected = keep if _copies.has(keep) else ""
		_overlay.queue_redraw()


# ---------------------------------------------------------
# 畫面：選取、拖拉
# ---------------------------------------------------------

func _make_preview() -> Control:
	var holder: Control = Control.new()
	holder.custom_minimum_size = SCREEN * SCALE
	holder.clip_contents = true
	var container: SubViewportContainer = SubViewportContainer.new()
	container.scale = Vector2(SCALE, SCALE)
	container.size = SCREEN
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(container)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(SCREEN)
	_viewport.gui_disable_input = true
	_viewport.transparent_bg = false
	container.add_child(_viewport)
	_screen = Control.new()
	_screen.size = SCREEN
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(_screen)
	var background: ColorRect = ColorRect.new()
	background.color = Color(0.22, 0.27, 0.25)
	background.size = SCREEN
	_screen.add_child(background)
	var grid: Control = Control.new()                                # 每 80 像素一條淡淡的線、正中間的十字
	grid.size = SCREEN
	grid.draw.connect(func() -> void:
		for x: int in range(80, int(SCREEN.x), 80):
			grid.draw_line(Vector2(x, 0), Vector2(x, SCREEN.y), Color(1, 1, 1, 0.05))
		for y: int in range(80, int(SCREEN.y), 80):
			grid.draw_line(Vector2(0, y), Vector2(SCREEN.x, y), Color(1, 1, 1, 0.05))
		grid.draw_line(Vector2(SCREEN.x / 2.0, 0), Vector2(SCREEN.x / 2.0, SCREEN.y), Color(1, 1, 1, 0.12))
		grid.draw_line(Vector2(0, SCREEN.y / 2.0), Vector2(SCREEN.x, SCREEN.y / 2.0), Color(1, 1, 1, 0.12)))
	_screen.add_child(grid)
	_overlay = Control.new()
	_overlay.size = SCREEN * SCALE
	_overlay.focus_mode = Control.FOCUS_CLICK
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.draw.connect(_draw_overlay)
	_overlay.gui_input.connect(_overlay_input)
	holder.add_child(_overlay)
	return holder


## 畫面上這個點（遊戲畫面的像素）是哪個介面（後面加的在上面）
func item_at(at: Vector2) -> String:
	var paths: Array = _copies.keys()
	paths.reverse()
	for path: String in paths:
		if (_copies[path] as Control).visible and _rect_of(path).grow(4.0).has_point(at):
			return path
	return ""


func _rect_of(path: String) -> Rect2:
	var copy: Control = _copies[path]
	return Rect2(copy.position, copy.size)


## 改大小的把手：四個角、四邊的中間。edge＝Vector2i(-1 左／0 中／1 右, -1 上／0 中／1 下)
func _handle_rect(path: String, edge: Vector2i) -> Rect2:
	var rect: Rect2 = _rect_of(path)
	var half: float = HANDLE / SCALE / 2.0
	var at: Vector2 = rect.get_center() + Vector2(edge) * rect.size / 2.0
	return Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0)


const EDGES: Array[Vector2i] = [Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]


## 這個點在選到的那個的哪個把手上（沒有＝(0, 0)）
func _edge_at(at: Vector2) -> Vector2i:
	if selected == "":
		return Vector2i.ZERO
	for edge: Vector2i in EDGES:
		if _handle_rect(selected, edge).has_point(at):
			return edge
	return Vector2i.ZERO


func _overlay_input(event: InputEvent) -> void:
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		var at: Vector2 = button.position / SCALE
		if button.pressed:
			_press(at)
		elif not _drag.is_empty():
			_release()
		_overlay.accept_event()
		return
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and not _drag.is_empty():
		_move_to(motion.position / SCALE, not motion.shift_pressed)
		_overlay.accept_event()
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and (key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE) and selected != "":
		delete_selected()
		_overlay.accept_event()


func _press(at: Vector2) -> void:
	var edge: Vector2i = _edge_at(at)
	var path: String = selected if edge != Vector2i.ZERO else item_at(at)
	if path != selected:
		select(path)
	if path == "":
		_overlay.queue_redraw()
		return
	var copy: Control = _copies[path]
	_drag = {"path": path, "edge": edge, "from": at, "start": Vector4(copy.offset_left, copy.offset_top, copy.offset_right, copy.offset_bottom), "start_position": copy.position, "moved": false}
	_overlay.queue_redraw()


func _move_to(at: Vector2, snap: bool) -> void:
	var copy: Control = _copies[_drag["path"]]
	var start: Vector4 = _drag["start"]
	var delta: Vector2 = at - (_drag["from"] as Vector2)
	if not _drag["moved"]:
		if delta.length() < 3.0:
			return
		will_change.emit()                                           # 真的開始拖才記上一步
		_drag["moved"] = true
	var edge: Vector2i = _drag["edge"]
	if edge != Vector2i.ZERO:
		var from: Vector2 = _drag["start_position"]                    # 開始時的左上角、右下角（畫面上的像素）
		var to: Vector2 = from + Vector2(start.z - start.x, start.w - start.y)
		var left: float = from.x
		var top: float = from.y
		var right: float = to.x
		var bottom: float = to.y
		if edge.x == -1:
			left = minf(_snap_value(from.x + delta.x, snap), right - 16.0)
		elif edge.x == 1:
			right = maxf(_snap_value(to.x + delta.x, snap), left + 16.0)
		if edge.y == -1:
			top = minf(_snap_value(from.y + delta.y, snap), bottom - 16.0)
		elif edge.y == 1:
			bottom = maxf(_snap_value(to.y + delta.y, snap), top + 16.0)
		copy.offset_left = start.x + left - from.x
		copy.offset_top = start.y + top - from.y
		copy.offset_right = start.z + right - to.x
		copy.offset_bottom = start.w + bottom - to.y
	else:
		var target: Vector2 = (_drag["start_position"] as Vector2) + delta
		if snap:
			target = _snap_position(target, copy.size)
		var shift: Vector2 = target - copy.position
		copy.offset_left += shift.x
		copy.offset_right += shift.x
		copy.offset_top += shift.y
		copy.offset_bottom += shift.y
	_overlay.queue_redraw()


func _snap_value(value: float, snap: bool) -> float:
	return snappedf(value, SNAP) if snap else value


## 對齊：格線、畫面正中間、畫面邊緣（留 12 像素）
func _snap_position(at: Vector2, size: Vector2) -> Vector2:
	var result: Vector2 = at.snapped(Vector2(SNAP, SNAP))
	var center: Vector2 = at + size / 2.0
	if absf(center.x - SCREEN.x / 2.0) < SNAP * 1.5:
		result.x = (SCREEN.x - size.x) / 2.0
	if absf(center.y - SCREEN.y / 2.0) < SNAP * 1.5:
		result.y = (SCREEN.y - size.y) / 2.0
	result = result.clamp(Vector2(-size.x + 16, -size.y + 16), SCREEN - Vector2(16, 16))
	return result


func _release() -> void:
	var path: String = _drag["path"]
	var moved: bool = _drag["moved"]
	_drag.clear()
	if not moved:
		return
	var copy: Control = _copies[path]
	var ui: Dictionary = map.get("ui")
	var entry: Dictionary = (ui.get(path, {}) as Dictionary).duplicate()
	entry["offsets"] = Vector4(copy.offset_left, copy.offset_top, copy.offset_right, copy.offset_bottom)
	ui[path] = entry
	map.emit_changed()
	_overlay.queue_redraw()


func _draw_overlay() -> void:
	for path: String in _copies:
		if not (_copies[path] as Control).visible:
			continue
		var rect: Rect2 = _rect_of(path)
		var scaled: Rect2 = Rect2(rect.position * SCALE, rect.size * SCALE)
		if path == selected:
			_overlay.draw_rect(scaled, Color(1.0, 0.85, 0.3), false, 2.0)
			for edge: Vector2i in EDGES:
				var handle: Rect2 = _handle_rect(path, edge)
				_overlay.draw_rect(Rect2(handle.position * SCALE, handle.size * SCALE), Color(1.0, 0.85, 0.3))
				_overlay.draw_rect(Rect2(handle.position * SCALE, handle.size * SCALE), Color(0.1, 0.1, 0.1), false, 1.0)
		else:
			_overlay.draw_rect(scaled, Color(1, 1, 1, 0.25), false, 1.0)


## 關掉「顯示」的畫淡一點（還是選得到）
func _dim(path: String) -> void:
	var entry: Dictionary = (map.get("ui") as Dictionary).get(path, {}) if map != null else {}
	(_copies[path] as Control).modulate.a = 0.3 if not entry.get("visible", true) else 1.0


# ---------------------------------------------------------
# 右邊：選到的介面可以改什麼
# ---------------------------------------------------------

func _make_side() -> Control:
	var side: VBoxContainer = VBoxContainer.new()
	side.custom_minimum_size.x = 290
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_title)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = SCREEN.y * SCALE - 40
	side.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 8)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	column.add_child(_list)
	column.add_child(_grid)
	return side


func _show_side() -> void:
	for list: Node in [_grid, _list]:
		for child: Node in list.get_children():
			list.remove_child(child)
			child.queue_free()
	_overlay.queue_redraw()
	_delete_button.disabled = selected == "" or not is_added(selected)
	if map == null:
		_title.text = ""
		return
	if selected == "":
		_title.text = "點畫面上的介面，或從這裡選："
		for path: String in _copies:
			var config_of: Dictionary = items.get(path, {})
			var pick: Button = Button.new()
			pick.text = config_of.get("name", path.get_file() + "（自己加的）")
			pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
			pick.focus_mode = Control.FOCUS_NONE
			pick.add_theme_font_size_override("font_size", 15)
			pick.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			pick.pressed.connect(select.bind(path))
			_list.add_child(pick)
		_add_theme_fields()
		_add_settings(map_fields, true)
		return
	var config: Dictionary = items.get(selected, {})
	_title.text = config.get("name", selected.get_file() + "（自己加的）")
	var copy: Control = _copies[selected]
	var now: Dictionary = NetUiLayout.props_of(copy)
	now.merge((map.get("ui") as Dictionary).get(selected, {}), true)
	var path: String = selected
	var changed: Callable = func(key: String, value: Variant) -> void: set_prop(path, key, value)
	if config.get("hide", is_added(selected)):
		_field(LevelEditorForm.check("visible", "顯示"), now["visible"], changed)
	if (config.get("text", is_added(selected))) and now.has("text"):
		_field(LevelEditorForm.text("text", "文字"), now["text"], changed)
	if now.has("font_size"):
		_field(LevelEditorForm.number("font_size", "字的大小", 8, 120, 1, "", "", true), now["font_size"], changed)
		_field(LevelEditorForm.color("font_color", "字的顏色"), now["font_color"], changed)
		_field(LevelEditorForm.number("outline_size", "黑框粗細", 0, 24, 1, "", "字外面的黑邊", true), now["outline_size"], changed)
	if now.has("align"):
		_field(LevelEditorForm.options("align", "對齊", ["靠左", "置中", "靠右"], "", [0, 1, 2]), now["align"], changed)
	if now.has("panel_color"):
		_field(LevelEditorForm.color("panel_color", "底色"), now["panel_color"], changed)
		_field(LevelEditorForm.color("border_color", "邊框顏色"), now["border_color"], changed)
		_field(LevelEditorForm.number("radius", "圓角", 0, 40, 1, "", "", true), now["radius"], changed)
	if now.has("image"):
		var images: PackedStringArray = NetUiLayout.image_files()
		if not images.has(now["image"]):
			images.insert(0, now["image"])
		var names: Array = Array(images).map(func(file: String) -> String: return file.get_file() if file != "" else "（沒有）")
		_field(LevelEditorForm.options("image", "圖片", names, "專案裡的圖片（放進專案資料夾就會出現）", Array(images)), now["image"], changed)
		_field(LevelEditorForm.color("tint", "染色", "白色＝原本的顏色"), now["tint"], changed)
		_field(LevelEditorForm.check("keep_aspect", "保持比例", "不打勾＝拉滿整個框"), now["keep_aspect"], changed)
	_add_settings(config.get("fields", {}), false)


## 什麼都沒選時：整體主題（這張地圖的介面一起換）
func _add_theme_fields() -> void:
	var heading: Label = Label.new()                                 # 放在清單底下自己一塊（標題很長，放進右邊的表格會把欄位擠出去）
	heading.text = "整體主題（這張地圖的介面一起換）"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	_list.add_child(heading)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	_list.add_child(grid)
	var fonts: PackedStringArray = NetUiLayout.font_files()
	var font_values: Array = [""] + Array(fonts)
	var font_names: Array = ["專案預設"] + Array(fonts).map(func(file: String) -> String: return file.get_file().get_basename())
	if not font_values.has(_theme_now["font"]):
		font_values.append(_theme_now["font"])
		font_names.append(String(_theme_now["font"]).get_file().get_basename())
	var changed: Callable = func(key: String, value: Variant) -> void: set_theme_prop(key, value)
	var field: Callable = func(form: Dictionary, value: Variant) -> void: LevelEditorForm.add(grid, form, value, changed, 110, 15)
	field.call(LevelEditorForm.options("font", "字型", font_names, "專案裡的字型檔（.ttf／.otf／.woff2，放進專案資料夾就會出現）", font_values), _theme_now["font"])
	field.call(LevelEditorForm.number("font_size", "字的大小", 8, 96, 1, "", "沒有自己設大小的字", true), _theme_now["font_size"])
	field.call(LevelEditorForm.color("font_color", "字的顏色", "沒有自己設顏色的字"), _theme_now["font_color"])
	field.call(LevelEditorForm.number("outline_size", "黑框粗細", 0, 24, 1, "", "字外面的黑邊", true), _theme_now["outline_size"])
	field.call(LevelEditorForm.color("panel_color", "面板底色"), _theme_now["panel_color"])
	field.call(LevelEditorForm.color("border_color", "面板邊框"), _theme_now["border_color"])
	field.call(LevelEditorForm.number("radius", "面板圓角", 0, 40, 1, "", "", true), _theme_now["radius"])
	var reset: Button = Button.new()
	reset.text = "主題回到預設"
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_size_override("font_size", 14)
	reset.pressed.connect(func() -> void:
		set_theme_prop("_reset", true)
		say.call("整體主題回到預設（net_theme.tres）"))
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_list.add_child(reset)


func _heading(text: String) -> void:
	var heading: Label = Label.new()
	heading.text = text
	heading.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	_grid.add_child(heading)
	_grid.add_child(Control.new())


func _field(field: Dictionary, value: Variant, changed: Callable) -> void:
	LevelEditorForm.add(_grid, field, value, changed, 110, 15)


## 地圖 settings 的欄位（headings＝每個節點前面加標題）
func _add_settings(sections: Dictionary, headings: bool) -> void:
	var settings: Dictionary = map.get("settings")
	for path: String in sections:
		if not _samples.has(path) or not settings.has(path):
			continue
		if headings:
			_heading(titles.get(path, path))
		for field: Dictionary in LevelEditorForm.fields_of(_samples[path], sections[path]):
			var name: String = field["name"]
			field["label"] = labels.get(name, field["label"])
			_field(field, settings[path].get(name), func(_field_name: String, value: Variant) -> void: set_setting(path, name, value))


func _load_samples() -> void:
	if template == "":
		return
	var wanted: Dictionary = map_fields.duplicate()
	for config: Dictionary in items.values():
		wanted.merge(config.get("fields", {}))
	var root: Node = (load(template) as PackedScene).instantiate()
	for path: String in wanted:
		var node: Node = root.get_node_or_null(path)
		if node != null:
			_samples[path] = NetSettingsPage.sample_of(node)
	root.free()


func _tool_button(row: Control, text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	row.add_child(button)
	return button
