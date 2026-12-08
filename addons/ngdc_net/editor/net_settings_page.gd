class_name NetSettingsPage
extends PanelContainer
## 關卡編輯器的設定頁（「規則」「介面」都用這個）：改關卡裡幾個節點的檢查器數值，跟關卡一起存。
## 中文名字、說明讀那個腳本 @export 上面的 ## 註解；上一步、讀檔都會自動更新。
##
## 用法（編輯器的 _build_pages()）：
##   var page := NetSettingsPage.new()
##   page.template = "res://…/levels/我的關卡.tscn"        # 從這個場景讀欄位的樣子
##   page.sections = {"NetRound": ["duration"], "HUD": ["hint_seconds"]}   # 節點 → 欄位（照順序）
##   page.titles = {"NetRound": "一局"}                     # 每一段的標題
##   page.will_change.connect(remember)
##   add_page("規則", page, Rect2(64, 48, 1196, 640))
## 地圖（map）要有 settings：{節點: {欄位: 值}}；在 _map_shown() 設 page.map、呼叫 page.refresh()。

## 要改之前（編輯器記上一步）
signal will_change()

## 從哪個場景讀欄位的樣子（樣本只讀，不放進場景樹）
var template: String = ""
## 節點 → 欄位（照這個順序）
var sections: Dictionary = {}
## 每一段的標題：節點 → 標題（沒寫就用節點名字）
var titles: Dictionary = {}
## 註解第一句不適合當名字的，在這裡改：欄位 → 名字
var labels: Dictionary = {}
## 這幾個欄位前面空一行，分段比較好找
var breaks: Array = []
## 正在改的地圖（要有 settings）
var map: Resource
var say: Callable = func(_text: String) -> void: pass

var _grid: GridContainer
## 節點 → 拿來讀欄位的樣本
var _samples: Dictionary = {}


## 拿來讀欄位的樣本：是場景的就重新做一份（有些積木一建立就自己加子節點，複製會出錯）
static func sample_of(node: Node) -> Node:
	if node.scene_file_path != "":
		return (load(node.scene_file_path) as PackedScene).instantiate()
	return node.duplicate()


func _ready() -> void:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	var root: Node = (load(template) as PackedScene).instantiate()
	for path: String in sections:
		var node: Node = root.get_node_or_null(path)
		if node != null:
			_samples[path] = NetSettingsPage.sample_of(node)
	root.free()


func _exit_tree() -> void:
	for node: Node in _samples.values():
		node.free()
	_samples.clear()


func commit() -> void:
	LevelEditorForm.commit(self)


## 換了地圖、上一步：重新讀
func refresh() -> void:
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if map == null:
		return
	var settings: Dictionary = map.get("settings")
	for path: String in sections:
		if not _samples.has(path) or not settings.has(path):
			continue
		_heading(titles.get(path, path))
		var count: int = 0
		for field: Dictionary in LevelEditorForm.fields_of(_samples[path], sections[path]):
			if breaks.has(field["name"]) and count % 2 == 1:
				_spacer(2)
				count += 1
			var name: String = field["name"]
			field["label"] = labels.get(name, field["label"])
			LevelEditorForm.add(_grid, field, settings[path].get(name), func(_field: String, value: Variant) -> void: set_value(path, name, value), 190, 15)
			count += 1
		if count % 2 == 1:
			_spacer(2)


## 改一個值（節點、欄位）
func set_value(path: String, field: String, value: Variant) -> void:
	var settings: Dictionary = map.get("settings")
	if settings[path].get(field) == value:
		return
	will_change.emit()
	settings[path][field] = value
	map.emit_changed()


## all 拿掉 other 有的欄位（例：全部的設定拿掉「介面」頁的＝「規則」頁的）
static func without(all: Dictionary, other: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for path: String in all:
		var fields: Array = (all[path] as Array).filter(func(field: String) -> bool: return not other.get(path, []).has(field))
		if not fields.is_empty():
			result[path] = fields
	return result


## 一段的標題（占一整行）
func _heading(text: String) -> void:
	_spacer(4)
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_grid.add_child(label)
	_spacer(3)


func _spacer(count: int) -> void:
	for i: int in count:
		_grid.add_child(Control.new())
