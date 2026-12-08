class_name NetGadgetPanel
extends PanelContainer
## 地圖頁右邊的面板：點到的金幣、彈跳板、傳送門（NetGadgets），改它的數值。
## map 要有 things（陣列）和 anchor_cell(thing)、move_thing(thing, cell)、emit_changed()。

## 要改之前（編輯器記上一步）
signal will_change()
signal delete_pressed()

var map: Resource
## 第幾個（沒選＝-1）
var index: int = -1

var _title: Label
var _note: Label
var _grid: GridContainer
var _delete: Button


func _ready() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	box.add_child(_title)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_font_size_override("font_size", 14)
	_note.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	box.add_child(_note)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 6)
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_grid)
	_delete = Button.new()
	_delete.focus_mode = Control.FOCUS_NONE
	_delete.pressed.connect(func() -> void: delete_pressed.emit())
	LevelEditorStyle.paint(_delete, LevelEditorStyle.DANGER)
	box.add_child(_delete)


func commit() -> void:
	LevelEditorForm.commit(self)


## 換了一個、上一步：重新讀
func refresh() -> void:
	var things: Array = map.get("things") if map != null else []
	visible = index >= 0 and index < things.size()
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if not visible:
		return
	var thing: Dictionary = things[index]
	var kind: String = thing["kind"]
	_title.text = "%s：%s" % [NetGadgets.NAMES[kind], thing["name"]]
	_note.text = NetGadgets.note(kind)
	_delete.text = "刪掉這個%s" % NetGadgets.NAMES[kind]
	for field: Dictionary in NetGadgets.fields(kind):
		LevelEditorForm.add(_grid, field, thing["values"][field["name"]], _set_value, 150, 15)


func _set_value(field: String, value: Variant) -> void:
	var thing: Dictionary = (map.get("things") as Array)[index]
	if thing["values"][field] == value:
		return
	will_change.emit()
	var middle: Vector2i = map.call("anchor_cell", thing)           # 彈跳板換方向會變直的：點的那一格不動
	thing["values"][field] = value
	map.call("move_thing", thing, middle)
	map.emit_changed()
