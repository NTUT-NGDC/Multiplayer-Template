class_name NetUiLayout
extends RefCounted
## 關卡編輯器「介面」頁改的東西：位置、大小、字、顏色，還有自己加的文字和面板。
## 地圖的 ui 存成 {節點路徑: {改了什麼: 值}}，做關卡時（build）用 apply() 套上去，存檔就寫進關卡場景。
##
## 一個節點可以改的：
##   "offsets"（Vector4：左、上、右、下）、"text"、"font_size"、"font_color"、"outline_size"、
##   "align"（0 左、1 中、2 右）、"visible"、"panel_color"、"border_color"、"radius"、
##   圖片的 "image"（檔案路徑）、"tint"（染色）、"keep_aspect"（保持比例）
## 自己加的多一個 "_add"（"text"、"panel"、"image"）；刪掉存過的加的：{"_delete": true}
## 整體主題放在 ui["_theme"]：{"font"（字型檔，空的＝專案預設）、"font_size"、"font_color"、"outline_size"、
##   "panel_color"、"border_color"、"radius"}；{"_reset": true} 先回到 net_theme.tres 再改

## 自己加的節點會帶這個標記（存進場景，下次讀得出來）
const ADDED: StringName = &"ui_added"
## 倒數、剩幾秒、結果放在 NetRound 底下的這個名字
const ROUND_UI: String = "NetRound/NetRoundUI"
## 自己加的東西放在哪個 CanvasLayer 底下
const ADD_PARENT: String = "HUD"
const THEME: String = "res://addons/ngdc_net/ui/net_theme.tres"
## ui 裡放整體主題的 key
const THEME_KEY: String = "_theme"
## 這張地圖自己的主題帶這個標記（下次讀關卡認得出來）
const THEME_MARK: StringName = &"ui_theme"
## 新加的圖片一開始用哪張
const DEFAULT_IMAGE: String = "res://icon.svg"


## 把 ui 套到 root（關卡，還沒放進場景樹）
static func apply(root: Node, ui: Dictionary) -> void:
	for path: String in ui:
		if path.begins_with(ROUND_UI + "/") or path == THEME_KEY:
			ensure_round_ui(root)
			break
	if ui.has(THEME_KEY):
		_apply_theme(root, ui[THEME_KEY])
	for path: String in ui:
		if path == THEME_KEY:
			continue
		var entry: Dictionary = ui[path]
		var node: Control = root.get_node_or_null(path) as Control
		if entry.get("_delete", false):
			if node != null and node.has_meta(ADDED):
				node.get_parent().remove_child(node)
				node.free()
			continue
		if node == null and entry.has("_add"):
			node = _make(root, path, entry["_add"])
		if node == null:
			continue
		_make_editable(root, node)                                    # 存檔、試玩（打包）都要
		set_props(node, entry)


## NetRound 底下放一份倒數、剩幾秒、結果的畫面（關卡裡沒有的話）。回傳它（沒有 NetRound＝null）
static func ensure_round_ui(root: Node) -> Node:
	var round_node: NetRound = root.get_node_or_null("NetRound") as NetRound
	if round_node == null:
		return null
	var found: Node = root.get_node_or_null(ROUND_UI)
	if found != null or round_node.ui_scene == null:
		return found
	var ui_node: Node = round_node.ui_scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)   # 要打包（存檔、試玩），改的才存得下來
	round_node.add_child(ui_node)
	ui_node.name = ROUND_UI.get_file()
	ui_node.owner = root
	return ui_node


## 改一個介面節點
static func set_props(node: Control, entry: Dictionary) -> void:
	if entry.has("offsets"):
		var offsets: Vector4 = entry["offsets"]
		node.offset_left = offsets.x
		node.offset_top = offsets.y
		node.offset_right = offsets.z
		node.offset_bottom = offsets.w
	if entry.has("text") and "text" in node:
		node.set("text", entry["text"])
	if entry.has("font_size"):
		node.add_theme_font_size_override("font_size", entry["font_size"])
	if entry.has("font_color"):
		node.add_theme_color_override("font_color", entry["font_color"])
	if entry.has("outline_size"):
		node.add_theme_constant_override("outline_size", entry["outline_size"])
	if entry.has("align") and node is Label:
		(node as Label).horizontal_alignment = entry["align"]
	if entry.has("visible"):
		node.visible = entry["visible"]
	if entry.has("panel_color") or entry.has("border_color") or entry.has("radius"):
		var style: StyleBoxFlat = panel_style(node).duplicate() as StyleBoxFlat
		style.bg_color = entry.get("panel_color", style.bg_color)
		style.border_color = entry.get("border_color", style.border_color)
		style.set_corner_radius_all(entry.get("radius", style.corner_radius_top_left))
		node.add_theme_stylebox_override("panel", style)
	var picture: TextureRect = node as TextureRect
	if picture != null:
		if entry.has("image") and ResourceLoader.exists(entry["image"]):
			picture.texture = load(entry["image"]) as Texture2D
		if entry.has("tint"):
			picture.self_modulate = entry["tint"]
		if entry.has("keep_aspect"):
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if entry["keep_aspect"] else TextureRect.STRETCH_SCALE


## 現在的樣子（給右邊的欄位用；node 要在場景樹裡才讀得到主題）
static func props_of(node: Control) -> Dictionary:
	var result: Dictionary = {
		"offsets": Vector4(node.offset_left, node.offset_top, node.offset_right, node.offset_bottom),
		"visible": node.visible,
	}
	if node is Label or node is Button:
		result["text"] = node.get("text")
		result["font_size"] = node.get_theme_font_size("font_size")
		result["font_color"] = node.get_theme_color("font_color")
		result["outline_size"] = node.get_theme_constant("outline_size")
	if node is Label:
		result["align"] = (node as Label).horizontal_alignment
	if node is PanelContainer:
		var style: StyleBoxFlat = panel_style(node)
		result["panel_color"] = style.bg_color
		result["border_color"] = style.border_color
		result["radius"] = style.corner_radius_top_left
	if node is TextureRect:
		var picture: TextureRect = node
		result["image"] = picture.texture.resource_path if picture.texture != null else ""
		result["tint"] = picture.self_modulate
		result["keep_aspect"] = picture.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return result


# ---- 整體主題 ----

## 關卡現在用的主題（改過的就是那一份，沒改過＝net_theme.tres）
static func current_theme(root: Node) -> Theme:
	for node: Control in _themed(root):
		if node.theme != null and node.theme.has_meta(THEME_MARK):
			return node.theme
	return load(THEME) as Theme


## 主題現在的樣子（給右邊的欄位用）
static func theme_values(theme: Theme) -> Dictionary:
	var style: StyleBoxFlat = theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
	return {
		"font": theme.default_font.resource_path if theme.default_font != null else "",
		"font_size": theme.default_font_size,
		"font_color": theme.get_color("font_color", "Label"),
		"outline_size": theme.get_constant("outline_size", "Label"),
		"panel_color": style.bg_color if style != null else Color.BLACK,
		"border_color": style.border_color if style != null else Color.WHITE,
		"radius": style.corner_radius_top_left if style != null else 0,
	}


## 照 values 做一份主題：從 base 複製一份再改
static func make_theme(base: Theme, values: Dictionary) -> Theme:
	var theme: Theme = base.duplicate(true) as Theme
	theme.set_meta(THEME_MARK, true)
	if values.has("font"):
		theme.default_font = load(values["font"]) as Font if values["font"] != "" and ResourceLoader.exists(values["font"]) else null
	if values.has("font_size"):
		theme.default_font_size = values["font_size"]
	if values.has("font_color"):
		theme.set_color("font_color", "Label", values["font_color"])
	if values.has("outline_size"):
		theme.set_constant("outline_size", "Label", values["outline_size"])
	var style: StyleBoxFlat = theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
	if style != null:
		style.bg_color = values.get("panel_color", style.bg_color)
		style.border_color = values.get("border_color", style.border_color)
		style.set_corner_radius_all(values.get("radius", style.corner_radius_top_left))
	return theme


## 專案裡的字型檔、圖片檔（給下拉選單）
static func font_files() -> PackedStringArray:
	return _files_in("res://", ["ttf", "otf", "woff", "woff2", "fnt"])


static func image_files() -> PackedStringArray:
	return _files_in("res://", ["png", "jpg", "jpeg", "svg", "webp"])


static func _files_in(dir: String, extensions: Array) -> PackedStringArray:
	var result: PackedStringArray = []
	for file: String in ResourceLoader.list_directory(dir):
		if file.begins_with("."):
			continue
		var path: String = dir.path_join(file)
		if file.ends_with("/"):
			if file != "_dev/":
				result.append_array(_files_in(path.trim_suffix("/"), extensions))
		elif extensions.has(file.get_extension().to_lower()):
			result.append(path)
	return result


static func _apply_theme(root: Node, values: Dictionary) -> void:
	var base: Theme = load(THEME) as Theme if values.get("_reset", false) else current_theme(root)
	var theme: Theme = make_theme(base, values)
	for node: Control in _themed(root):
		node.theme = theme
		_make_editable(root, node)


## 跟著整體主題換的介面：用 net_theme.tres 或這張地圖主題的，還有 CanvasLayer 底下第一層沒設主題的
static func _themed(root: Node) -> Array[Control]:
	var result: Array[Control] = []
	var base: Theme = load(THEME) as Theme
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		var control: Control = node as Control
		if control == null:
			continue
		if control.theme == base or (control.theme != null and control.theme.has_meta(THEME_MARK)) or (control.theme == null and control.get_parent() is CanvasLayer):
			result.append(control)
	return result


## 面板現在的底（不是 StyleBoxFlat 就用主題檔的）
static func panel_style(node: Control) -> StyleBoxFlat:
	var style: StyleBoxFlat = node.get_theme_stylebox("panel") as StyleBoxFlat if node.is_inside_tree() or node.has_theme_stylebox_override("panel") else null
	if style == null:
		style = (load(THEME) as Theme).get_stylebox("panel", "PanelContainer") as StyleBoxFlat
	return style


## 關卡裡自己加的介面（帶 ADDED 標記的）
static func added_paths(root: Node) -> PackedStringArray:
	var result: PackedStringArray = []
	var parent: Node = root.get_node_or_null(ADD_PARENT)
	if parent != null:
		for child: Node in parent.get_children():
			if child.has_meta(ADDED):
				result.append(String(root.get_path_to(child)))
	return result


## 自己加的：取一個還沒用過的名字（文字1、文字2……）
static func free_path(root: Node, ui: Dictionary, kind: String) -> String:
	var base: String = {"text": "文字", "panel": "面板", "image": "圖片"}.get(kind, "面板")
	var i: int = 1
	while true:
		var path: String = "%s/%s%d" % [ADD_PARENT, base, i]
		if root.get_node_or_null(path) == null and not ui.has(path):
			return path
		i += 1
	return ""


## 新加的文字、面板一開始的樣子
static func new_entry(kind: String, at: Vector2) -> Dictionary:
	var size: Vector2 = {"text": Vector2(240, 48), "image": Vector2(128, 128)}.get(kind, Vector2(320, 160))
	var entry: Dictionary = {"_add": kind, "offsets": Vector4(at.x, at.y, at.x + size.x, at.y + size.y)}
	if kind == "text":
		entry["text"] = "新的文字"
		entry["font_size"] = 24
	elif kind == "image":
		entry["image"] = DEFAULT_IMAGE
	return entry


static func _make(root: Node, path: String, kind: String) -> Control:
	var parent: Node = root.get_node_or_null(path.get_base_dir())
	if parent == null:
		parent = CanvasLayer.new()
		parent.name = path.get_base_dir()
		root.add_child(parent)
		parent.owner = root
	var node: Control
	if kind == "text":
		var label: Label = Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		node = label
	elif kind == "image":
		var picture: TextureRect = TextureRect.new()
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		node = picture
	else:
		node = PanelContainer.new()
	node.name = path.get_file()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.theme = current_theme(root)
	node.set_meta(ADDED, true)
	parent.add_child(node)
	node.owner = root
	return node


## 改到別的場景裡的節點（例如 NetRoundUI 裡的「剩幾秒」）：那個場景要打開 Editable Children 才存得下來
static func _make_editable(root: Node, node: Node) -> void:
	var at: Node = node.get_parent()
	while at != null and at != root:
		if at.scene_file_path != "" and at.owner == root:
			root.set_editable_instance(at, true)
			return
		at = at.get_parent()
