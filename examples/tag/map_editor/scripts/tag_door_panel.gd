class_name TagDoorPanel
extends PanelContainer
## 地圖頁右邊的面板：點到的那扇門，改方向、長度、時間這些數值。

## 要改之前（編輯器記上一步）
signal will_change()
signal delete_pressed()

var map: TagMap
## 第幾扇門（沒選＝-1）
var index: int = -1
var say: Callable = func(_text: String) -> void: pass

var _title: Label
var _grid: GridContainer


func _ready() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	box.add_child(_title)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_grid)
	var delete: Button = Button.new()
	delete.text = "刪掉這扇門"
	delete.focus_mode = Control.FOCUS_NONE
	delete.pressed.connect(func() -> void: delete_pressed.emit())
	LevelEditorStyle.paint(delete, LevelEditorStyle.DANGER)
	box.add_child(delete)


func commit() -> void:
	LevelEditorForm.commit(self)


## 換了門、上一步：重新讀
func refresh() -> void:
	visible = map != null and index >= 0 and index < map.doors.size()
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if not visible:
		return
	var door: Dictionary = map.doors[index]
	_title.text = "門：%s" % door["name"]
	LevelEditorForm.add(_grid, LevelEditorForm.options("vertical", "方向", ["橫的", "直的"], "直的門擋左右、橫的門擋上下", [false, true]), door["vertical"], _set_shape, 170, 15)
	LevelEditorForm.add(_grid, LevelEditorForm.number("length", "長度", 2, 20, 1, " 格", "門有幾格長（一格 16 px）", true), door["length"], _set_shape, 170, 15)
	for field: Dictionary in TagMap.door_fields():
		LevelEditorForm.add(_grid, field, door["values"][field["name"]], _set_value, 170, 15)


## 改方向、長度：中心不動
func _set_shape(field: String, value: Variant) -> void:
	var door: Dictionary = map.doors[index]
	if door[field] == value:
		return
	will_change.emit()
	var middle: Vector2i = TagMap.cell_of(TagMap.door_rect(door).get_center())
	door[field] = value
	map.move_door(door, middle)
	map.open_doorway(door)
	map.emit_changed()


func _set_value(field: String, value: Variant) -> void:
	var door: Dictionary = map.doors[index]
	if door["values"][field] == value:
		return
	will_change.emit()
	door["values"][field] = value
	map.emit_changed()
