class_name NetUiLayout
extends RefCounted
## 關卡編輯器「介面」頁改的東西：位置、大小、字、顏色，還有自己加的文字和面板。
## 地圖的 ui 存成 {節點路徑: {改了什麼: 值}}，做關卡時（build）用 apply() 套上去，存檔就寫進關卡場景。
##
## 一個節點可以改的：
##   "offsets"（Vector4：左、上、右、下）、"text"、"font_size"、"font_color"、"outline_size"、
##   "align"（0 左、1 中、2 右）、"visible"、"panel_color"、"border_color"、"radius"
## 自己加的多一個 "_add"（"text" 或 "panel"）；刪掉存過的加的：{"_delete": true}

## 自己加的節點會帶這個標記（存進場景，下次讀得出來）
const ADDED: StringName = &"ui_added"
## 倒數、剩幾秒、結果放在 NetRound 底下的這個名字
const ROUND_UI: String = "NetRound/NetRoundUI"
## 自己加的東西放在哪個 CanvasLayer 底下
const ADD_PARENT: String = "HUD"
const THEME: String = "res://addons/ngdc_net/ui/net_theme.tres"


## 把 ui 套到 root（關卡，還沒放進場景樹）
static func apply(root: Node, ui: Dictionary) -> void:
	for path: String in ui:
		if path.begins_with(ROUND_UI + "/"):
			ensure_round_ui(root)
			break
	for path: String in ui:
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
	var base: String = "文字" if kind == "text" else "面板"
	var i: int = 1
	while true:
		var path: String = "%s/%s%d" % [ADD_PARENT, base, i]
		if root.get_node_or_null(path) == null and not ui.has(path):
			return path
		i += 1
	return ""


## 新加的文字、面板一開始的樣子
static func new_entry(kind: String, at: Vector2) -> Dictionary:
	var size: Vector2 = Vector2(240, 48) if kind == "text" else Vector2(320, 160)
	var entry: Dictionary = {"_add": kind, "offsets": Vector4(at.x, at.y, at.x + size.x, at.y + size.y)}
	if kind == "text":
		entry["text"] = "新的文字"
		entry["font_size"] = 24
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
	else:
		node = PanelContainer.new()
	node.name = path.get_file()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.theme = load(THEME) as Theme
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
