class_name CoopRulePage
extends PanelContainer
## 「規則」頁：改關卡裡鏈子、復活、一局的時間……的檢查器數值，跟關卡一起存。
## 要改哪些欄位在 CoopMap.SETTINGS；中文名字、說明讀那個腳本 @export 上面的 ## 註解。

## 要改之前（編輯器記上一步）
signal will_change()

## 每一段的標題：節點 → 標題
const TITLES: Dictionary[String, String] = {
	"Chain": "鏈子（玩家兩兩綁在一起）", "Respawner": "掉下去、被怪碰到", "NetRound": "一局",
	"CoopRules": "過關", "PlayerSpawner": "測試", "Ground": "顏色",
}
## 註解第一句不適合當名字的，在這裡改
const LABELS: Dictionary[String, String] = {"enabled": "綁在一起", "test_dummies": "單機測試假人"}

var map: CoopMap
var say: Callable = func(_text: String) -> void: pass

var _grid: GridContainer
## 節點 → 拿來讀欄位的樣本（只讀不放進場景樹）
var _samples: Dictionary = {}


func _ready() -> void:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	var root: Node = (load(CoopMap.TEMPLATE) as PackedScene).instantiate()
	for path: String in CoopMap.SETTINGS:
		var node: Node = root.get_node_or_null(path)
		if node != null:
			_samples[path] = node.duplicate()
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
	for path: String in CoopMap.SETTINGS:
		if not _samples.has(path) or not map.settings.has(path):
			continue
		_heading(TITLES.get(path, path))
		var count: int = 0
		for field: Dictionary in LevelEditorForm.fields_of(_samples[path], CoopMap.SETTINGS[path]):
			var name: String = field["name"]
			field["label"] = LABELS.get(name, field["label"])
			LevelEditorForm.add(_grid, field, map.settings[path].get(name), func(_field: String, value: Variant) -> void: _set_value(path, name, value), 190, 15)
			count += 1
		if count % 2 == 1:
			_spacer(2)


func _set_value(path: String, field: String, value: Variant) -> void:
	if map.settings[path].get(field) == value:
		return
	will_change.emit()
	map.settings[path][field] = value
	map.emit_changed()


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
